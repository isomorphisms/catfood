# Dell OptiPlex SFF Plus 7010 on Windows

[Host profile (TSV)](../docs/observations/dell-optiplex-sff-plus-7010-2026-12-28.tsv) · [PCI devices and drivers (TSV)](../docs/observations/dell-optiplex-sff-plus-7010-pci-2026-12-28.tsv)

This profile records one PC from Windows reports supplied on 2026-12-28.
The model name can apply to multiple machines. Cat Food has no Windows
provisioning selector for this profile.

## What Windows reported

| Component | Value |
| --- | --- |
| System | Dell Inc. OptiPlex SFF Plus 7010, Intel Q670 |
| OS | Microsoft Windows 11 Pro, 64-bit, version `10.0.26300`, build `26300` |
| Processor | 13th Gen Intel Core i7-13700, 16 physical cores, 24 logical processors |
| Physical memory | 16,853,479,424 bytes (15.70 GiB) reported by `Win32_ComputerSystem` |
| Display | Intel UHD Graphics 770 (`8086:A780`) |
| Accelerator | Intel GNA Scoring Accelerator (`8086:A74F`) |
| Storage controllers | NVMe (`1344:5411`) and SATA AHCI (`8086:7AE2`) |
| Network | Intel Wi-Fi 6E AX211 160MHz and Intel Ethernet I219-LM |

The host table names the source CIM class and property for each system,
processor and OS field. The memory figure is Windows' `TotalPhysicalMemory`.
DIMM sizes, disk capacity and free space remain unknown.

## Reading the PCI inventory

PnPUtil reported **15 Started and 3 Stopped**. PowerShell reported **18 OK**.
The SPI flash controller (`7AA4`), SMBus (`7AA3`) and shared SRAM (`7AA7`)
each have both `Stopped` and `OK` in the table. Keep those fields separate.
Neither listing records a functional test.

The reports came from these two commands.

```powershell
pnputil /enum-devices /connected /bus PCI
Get-PnpDevice -PresentOnly | Where-Object InstanceId -like 'PCI\*'
```

PowerShell truncated the instance IDs. Each class and device name pair
matched exactly once in both reports. Only `get_pnpdevice_status` comes from
PowerShell. All other columns come from PnPUtil. Read the first four fields
as hexadecimal strings in Windows `VEN`, `DEV`, `SUBSYS`, `REV` order.
The table omits local instance suffixes. Extension INF names are comma
separated and `-` means none were listed. Driver names reflect this installation.

## Build planning

The [Intel i7-13700 specifications](https://www.intel.com/content/www/us/en/products/sku/230490/intel-core-i713700-processor-30m-cache-up-to-5-20-ghz/specifications.html)
list Intel 64, eight performance cores, eight efficiency cores and AVX2.
The `cpu_spec` rows record those specifications separately from the CIM readings.
[PCI-SIG lists a Micron 2450 Gen3](https://pcisig.com/2450-gen3) with the
same IDs as the generic NVMe controller. The exact drive model is unconfirmed.

A native Windows x86-64 build remains unverified. These reports give no
compiler or SDK version, executable test, AVX2 probe or GPU workload result.
