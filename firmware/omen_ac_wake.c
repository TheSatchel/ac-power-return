#include <stddef.h>
#include <stdint.h>

typedef uint64_t Status;
typedef uint16_t Char16;

typedef struct {
    uint32_t a;
    uint16_t b;
    uint16_t c;
    uint8_t d[8];
} Guid;

typedef struct {
    uint64_t signature;
    uint32_t revision;
    uint32_t header_size;
    uint32_t crc;
    uint32_t reserved;
} TableHeader;

typedef struct {
    uint16_t year;
    uint8_t month, day, hour, minute, second, padding1;
    uint32_t nanosecond;
    int16_t timezone;
    uint8_t daylight, padding2;
} EfiTime;

typedef struct {
    TableHeader header;
    Status (*get_time)(EfiTime *, void *);
    void *functions_before_get_variable[5];
    Status (*get_variable)(const Char16 *, const Guid *, uint32_t *, size_t *, void *);
    void *get_next_variable_name;
    Status (*set_variable)(const Char16 *, const Guid *, uint32_t, size_t, const void *);
} RuntimeServices;

typedef struct {
    Guid guid;
    const void *table;
} ConfigEntry;

typedef struct {
    TableHeader header;
    const Char16 *firmware_vendor;
    uint32_t firmware_revision;
    void *console_handles_and_protocols[6];
    RuntimeServices *runtime;
    void *boot_services;
    size_t config_count;
    const ConfigEntry *config;
} SystemTable;

_Static_assert(offsetof(SystemTable, runtime) == 88, "Unexpected EFI system table layout");
_Static_assert(offsetof(SystemTable, config) == 112, "Unexpected EFI configuration table layout");
_Static_assert(offsetof(RuntimeServices, set_variable) == 88, "Unexpected EFI runtime table layout");

enum {
    kReportNew = 1,
    kReportUnmatchedBoard,
    kReportInvalidAcpi,
    kReportUnexpectedAddress,
    kReportExistingAlarm,
    kReportProbed,
    kReportVariableFailure,
    kReportAlarmReadbackFailure,
    kReportEnteringS5,
    kReportS5Returned,
};

typedef struct {
    uint32_t version;
    uint32_t stage;
    uint32_t pwrm;
    uint32_t pnva;
    uint32_t ac_timer_before;
    uint32_t dc_timer_before;
    uint32_t ac_policy_before;
    uint32_t dc_policy_before;
    uint32_t gpe_enable_before;
    uint32_t gpe_enable_armed;
    uint32_t requested_ac_seconds;
    uint32_t requested_after_ac_seconds;
} Report;

static const Guid acpi2 = {0x8868e871, 0xe4f1, 0x11d3, {0xbc,0x22,0x00,0x80,0xc7,0x3c,0x88,0x81}};
static const Guid trial = {0xd03e36fd, 0x9b09, 0x41a8, {0x8e,0x34,0xd9,0x0a,0xa1,0x7c,0xdb,0xf2}};
static const Char16 arm_name[] = L"OmenAcWakeArm";
static const Char16 report_name[] = L"OmenAcWakeReport";

static const uint16_t pm1_status = 0x1800;
static const uint16_t pm1_control = 0x1804;
static const uint16_t gpe_status = 0x186c;
static const uint16_t gpe_enable = 0x187c;
static const uint32_t wadt = UINT32_C(1) << 18;
static const uint32_t sleep_enable = UINT32_C(1) << 13;
static const uint32_t sleep_type_mask = UINT32_C(7) << 10;
static const uint32_t disabled_alarm = UINT32_MAX;

static uint16_t read16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static uint32_t read32(const uint8_t *p) {
    return (uint32_t)read16(p) | ((uint32_t)read16(p + 2) << 16);
}

static uint64_t read64(const uint8_t *p) {
    return (uint64_t)read32(p) | ((uint64_t)read32(p + 4) << 32);
}

static int equal(const void *lhs, const void *rhs, size_t count) {
    const uint8_t *a = lhs;
    const uint8_t *b = rhs;
    for (size_t i = 0; i < count; ++i) {
        if (a[i] != b[i]) return 0;
    }
    return 1;
}

static int checksum_ok(const uint8_t *p, size_t count) {
    uint8_t sum = 0;
    for (size_t i = 0; i < count; ++i) sum = (uint8_t)(sum + p[i]);
    return sum == 0;
}

static int acpi_table_ok(const uint8_t *p, const char *signature, uint32_t min, uint32_t max) {
    if (!p || !equal(p, signature, 4)) return 0;
    const uint32_t length = read32(p + 4);
    return length >= min && length <= max && checksum_ok(p, length);
}

static const uint8_t *find_dsdt(const SystemTable *system) {
    for (size_t i = 0; i < system->config_count; ++i) {
        if (!equal(&system->config[i].guid, &acpi2, sizeof(Guid))) continue;
        const uint8_t *rsdp = system->config[i].table;
        if (!rsdp || !equal(rsdp, "RSD PTR ", 8) || rsdp[15] < 2 ||
            read32(rsdp + 20) != 36 || !checksum_ok(rsdp, 20) || !checksum_ok(rsdp, 36)) return NULL;
        const uint8_t *xsdt = (const uint8_t *)(uintptr_t)read64(rsdp + 24);
        if (!acpi_table_ok(xsdt, "XSDT", 36, 65536)) return NULL;
        const uint32_t length = read32(xsdt + 4);
        for (uint32_t offset = 36; offset + 8 <= length; offset += 8) {
            const uint8_t *fadt = (const uint8_t *)(uintptr_t)read64(xsdt + offset);
            if (!acpi_table_ok(fadt, "FACP", 148, 4096)) continue;
            if (read32(fadt + 56) != pm1_status || read32(fadt + 64) != pm1_control ||
                read32(fadt + 80) != 0x1860 || fadt[89] != 2 || fadt[92] < 0x20) return NULL;
            const uint8_t *dsdt = (const uint8_t *)(uintptr_t)read64(fadt + 140);
            if (!acpi_table_ok(dsdt, "DSDT", 539530, 539530) || !equal(dsdt + 10, "HPQOEM", 6)) return NULL;
            return dsdt;
        }
        return NULL;
    }
    return NULL;
}

static uintptr_t find_pnva(const uint8_t *dsdt) {
    static const uint8_t pnva_name[] = {0x08, 'P', 'N', 'V', 'B', 0x0c};
    static const uint8_t pnv_shape[] = {0x08, 'P', 'N', 'V', 'L', 0x0b, 0x71, 0x03,
        0x5b, 0x80, 'P', 'N', 'V', 'A', 0x00, 'P', 'N', 'V', 'B', 'P', 'N', 'V', 'L'};
    for (uint32_t i = 36, end = read32(dsdt + 4); i + 32 <= end; ++i) {
        if (equal(dsdt + i, pnva_name, sizeof(pnva_name)) &&
            equal(dsdt + i + 10, pnv_shape, sizeof(pnv_shape))) return read32(dsdt + i + 6);
    }
    return 0;
}

static uint16_t read_io16(uint16_t port) {
    uint16_t value;
    __asm__ volatile("inw %w1, %0" : "=a"(value) : "d"(port) : "memory");
    return value;
}

static uint32_t read_io32(uint16_t port) {
    uint32_t value;
    __asm__ volatile("inl %w1, %0" : "=a"(value) : "d"(port) : "memory");
    return value;
}

static void write_io32(uint16_t port, uint32_t value) {
    __asm__ volatile("outl %0, %w1" : : "a"(value), "d"(port) : "memory");
}

static void write_io16(uint16_t port, uint16_t value) {
    __asm__ volatile("outw %0, %w1" : : "a"(value), "d"(port) : "memory");
}

static uint32_t read_pci_lpc(uint8_t offset) {
    const uint32_t before = read_io32(0xcf8);
    write_io32(0xcf8, UINT32_C(0x8000f800) | offset);
    const uint32_t value = read_io32(0xcfc);
    write_io32(0xcf8, before);
    return value;
}

static int save_report(RuntimeServices *runtime, Report *report, uint32_t stage) {
    report->stage = stage;
    return runtime->set_variable(report_name, &trial, 7, sizeof(*report), report) == 0;
}

static int consume_arm(RuntimeServices *runtime) {
    uint32_t command[9] = {0};
    size_t size = sizeof(command);
    if (runtime->get_variable(arm_name, &trial, NULL, &size, command) != 0 ||
        size != sizeof(command) || command[0] != UINT32_C(0x38413141)) return 0;
    if (runtime->set_variable(arm_name, &trial, 0, 0, NULL) != 0) return 0;
    EfiTime time;
    if (!runtime->get_time || runtime->get_time(&time, NULL) != 0 ||
        time.year < 2000 || time.year > 2099) return 0;
    const uint32_t year = time.year - 2000;
    const uint32_t minute = ((((year * 12 + time.month) * 32 + time.day) * 24 +
                              time.hour) * 60 + time.minute);
    for (size_t i = 1; i < sizeof(command) / sizeof(command[0]); ++i) {
        if (command[i] == minute) return 1;
    }
    return 0;
}

Status EfiMain(void *image, SystemTable *system) {
    (void)image;
    if (!system || !system->runtime || !system->runtime->get_variable ||
        !system->runtime->set_variable || system->config_count > 512) return 0;
    RuntimeServices *runtime = system->runtime;
    Report report = {.version = 1, .stage = kReportNew};
    const int arm = consume_arm(runtime);
    if (read_pci_lpc(0) != UINT32_C(0x7a8c8086) || read_pci_lpc(0x2c) != UINT32_C(0x8a1a103c)) {
        save_report(runtime, &report, kReportUnmatchedBoard);
        return 0;
    }
    const uint8_t *dsdt = find_dsdt(system);
    if (!dsdt) {
        save_report(runtime, &report, kReportInvalidAcpi);
        return 0;
    }
    const uintptr_t nvs = find_pnva(dsdt);
    report.pnva = (uint32_t)nvs;
    if (nvs < UINT32_C(0x10000) || nvs >= UINT32_C(0xc0000000) ||
        read16((const uint8_t *)nvs + 0x28f) != pm1_status) {
        save_report(runtime, &report, kReportUnexpectedAddress);
        return 0;
    }

    const uintptr_t pwrm = read32((const uint8_t *)nvs + 0x291);
    report.pwrm = (uint32_t)pwrm;
    if ((pwrm & 0xffff) || pwrm < UINT32_C(0xfd000000) || pwrm >= UINT32_C(0xfea00000)) {
        save_report(runtime, &report, kReportUnexpectedAddress);
        return 0;
    }

    volatile uint32_t *alarms = (volatile uint32_t *)(pwrm + 0x1800);
    report.ac_timer_before = alarms[0];
    report.dc_timer_before = alarms[1];
    report.ac_policy_before = alarms[2];
    report.dc_policy_before = alarms[3];
    report.gpe_enable_before = read_io32(gpe_enable);
    if (!arm) {
        save_report(runtime, &report, kReportProbed);
        return 0;
    }
    if (report.ac_timer_before != disabled_alarm || report.dc_timer_before != disabled_alarm) {
        save_report(runtime, &report, kReportExistingAlarm);
        return 0;
    }

    report.requested_ac_seconds = 12;
    report.requested_after_ac_seconds = 2;
    if (!save_report(runtime, &report, kReportEnteringS5)) return 0;

    write_io32(gpe_status, wadt);
    alarms[2] = report.requested_after_ac_seconds;
    alarms[0] = report.requested_ac_seconds;
    write_io32(gpe_enable, report.gpe_enable_before | wadt);
    report.gpe_enable_armed = read_io32(gpe_enable);

    uint32_t problem = kReportAlarmReadbackFailure;
    if ((report.gpe_enable_armed & wadt) && alarms[0] != 0 &&
        alarms[0] <= report.requested_ac_seconds && alarms[2] == report.requested_after_ac_seconds) {
        if (save_report(runtime, &report, kReportEnteringS5)) {
            write_io16(pm1_status, UINT16_C(1) << 8);
            const uint16_t control = (uint16_t)((read_io16(pm1_control) & ~(sleep_enable | sleep_type_mask)) |
                sleep_type_mask);
            write_io16(pm1_control, control);
            write_io16(pm1_control, (uint16_t)(control | sleep_enable));

            for (volatile uint32_t delay = 0; delay < 1000000; ++delay) {
                __asm__ volatile("pause");
            }
            problem = kReportS5Returned;
        } else {
            problem = kReportVariableFailure;
        }
    }
    alarms[0] = disabled_alarm;
    alarms[2] = report.ac_policy_before;
    write_io32(gpe_enable, report.gpe_enable_before);
    save_report(runtime, &report, problem);
    return 0;
}
