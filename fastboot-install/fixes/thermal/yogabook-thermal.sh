#!/system/bin/sh
# YB1-X90F flat module bundle. Some helpers are built in and some probes
# return ENODEV. Keep independent sensors available if one probe fails.
export PATH=/system/bin:/vendor/bin
load() {
    for name do
        [ -d "/sys/module/$name" ] && continue
        file=/vendor/lib/modules/$name.ko
        [ -f "$file" ] || continue
        insmod "$file" || continue
    done
}

load intel_soc_dts_iosf x86_pkg_temp_thermal
load intel_powerclamp
load acpi_thermal_rel int340x_thermal_zone int3400_thermal int3402_thermal int3403_thermal int3406_thermal

# The legacy PCI driver also uses the common processor's MMIO helpers.
load intel_rapl_common processor_thermal_rapl
load processor_thermal_mbox processor_thermal_rfim platform_temperature_control
load processor_thermal_wt_req processor_thermal_wt_hint processor_thermal_power_floor processor_thermal_soc_slider
load processor_thermal_device int3401_thermal processor_thermal_device_pci_legacy
load intel_soc_dts_thermal

# Register the driver only. Leave watchdog ownership and thermal policy alone.
load watchdog pretimeout_noop intel_pmc_bxt iTCO_wdt
exit 0
