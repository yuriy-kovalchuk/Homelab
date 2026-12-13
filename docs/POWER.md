# Power and running cost

Estimated electricity cost of the homelab, device by device, and how it changes
when yojimbo leaves the cluster and becomes a NAS. Written 2026-12-04.

## Price used

Italian household price, all-inclusive (energy, network charges, system
charges, excise, VAT). There is no official December 2026 figure; reference
points:

- ARERA reference price for vulnerable customers from 2026-01-01: 27.97 c€/kWh
  incl. taxes ([ARERA](https://arera.it/comunicati-stampa/dettaglio/elettricita-maggior-tutela-27-i-trimestre-2026-clienti-vulnerabili-calo-principali-voci-bolletta)).
- Average household price Q2 2026: 34.5 c€/kWh ([Segugio](https://tariffe.segugio.it/news-tariffe/prezzo-dell-elettricita-italia-quinta-al-mondo-e-seconda-nel-g20-00047994.aspx)).

Main figure: **0.30 €/kWh**, with 0.25 and 0.35 as bounds. Replace it with the
all-in price from your bill (total € ÷ kWh billed). Every device runs 24/7:
730 h/month, so **1 W running all the time = 0.73 kWh/month ≈ €0.22/month**.

## Where the numbers come from

| Source | Used for | Quality |
|---|---|---|
| Kepler `kepler_node_package_joules_total` / `kepler_node_dram_joules_total` (Intel RAPL / AMD RAPL), 7-day average | CPU package + RAM of every Talos node | Measured |
| `talos_sensor_power_watts` (amdgpu PPT), 7-day average | bahamut: R9700 (`hwmon3`) and Ryzen 7 255 SoC (`hwmon4`) | Measured |
| `nvidia_smi_power_draw_watts`, 7-day average | yojimbo GTX 1070 | Measured |
| Datasheets / typical values | Board, SSD, NIC, fans, PSU losses, HDDs, switches, AP, the two N150 Proxmox hosts | Estimated |

Mimir only keeps about 7.7 days, so the averages cover that window. All
nodes were up the whole time except yojimbo (~1 day of data before it went
`NotReady`). Kepler's `platform` value (~100 W per node) is a model estimate
and is **not** used; the RAPL package and DRAM values are.

Wall power = (measured CPU/GPU/RAM + estimated rest of the machine) ÷ PSU
efficiency (~88 % external brick, ~85 % ATX PSU at low load). **These are
estimates within about ±20 %.** A plug-in power meter (~€10–15) on each device,
or a smart plug that reports power, would replace them with real numbers.

> The live-USB session on yojimbo read ~60 W of CPU package power at idle with
> the cores at ~1 W and in C8. That reading is wrong. Under Talos the same CPU
> averaged 13.1 W, and that value is used here.

## Per device

| Device | Role | Measured (avg) | Est. at the wall | kWh/month | €/month @0.30 |
|---|---|---|---|---|---|
| gateway | Topton N150, 4 NICs: OPNsense + Tailscale VMs | — | 10 W | 7.3 | 2.19 |
| storage | Beelink ME Mini NAS, N150 + NVMe: TrueNAS VM | — (drives unknown) | 13 W | 9.5 | 2.85 |
| valefor | EliteDesk 800 G2 DM, i5-6400T | CPU 10.4 W + RAM 1.9 W | 19 W | 13.9 | 4.16 |
| ifrit | ProDesk 600 G3 DM, i5-6500T + 2.5G NIC | CPU 7.4 W + RAM 1.5 W | 16 W | 11.7 | 3.50 |
| shiva | EliteDesk 800 G3 DM, i5-6500 | CPU 6.8 W + RAM 0.9 W | 14 W | 10.2 | 3.07 |
| bahamut | Ryzen 7 255 mini-PC + R9700 over OCuLink (own PSU) | SoC 11.4 W + R9700 37.1 W | 68 W | 49.6 | 14.89 |
| ixion | Ryzen 7 6800H | offline (no disk) | 0 W | 0 | 0.00 |
| yojimbo (as a worker today) | i7-7700K, GTX 1070, SSD + WD Blue 1 TB | CPU 13.1 W + RAM 0.6 W + GPU 30.1 W | 66 W | 48.2 | 14.45 |
| network | USW-Flex-2.5G-8 (~8 W), MS105GS (~3 W), TL-WA1201 (~5 W) | — | 16 W | 11.7 | 3.50 |

The ISP router is not counted: it would run without the homelab too.

## Total: today vs. yojimbo as NAS

yojimbo as NAS: GTX 1070 removed, 2 × WD Red Plus 12 TB in a mirror, WD Blue
1 TB kept for backups, SSD as the boot disk.

| yojimbo as NAS | Estimate |
|---|---|
| CPU + RAM (no Kubernetes workloads) | ~11 W |
| Board, chipset, NIC, fans | ~10 W |
| 2 × WD Red Plus 12 TB (7200 rpm), mixed idle/active | ~11 W |
| WD Blue 1 TB + SSD | ~4.5 W |
| PSU losses (~85 %) | ~6 W |
| **At the wall** | **~42 W → 30.7 kWh → €9.20/month** |

| | Average power | kWh/month | €/month @0.25 | **€/month @0.30** | €/month @0.35 | **€/year @0.30** |
|---|---|---|---|---|---|---|
| Today (yojimbo = worker) | 222 W | 162 | 40.52 | **48.62** | 56.72 | **583** |
| yojimbo = NAS | 198 W | 145 | 36.14 | **43.36** | 50.59 | **520** |
| Difference | −24 W | −17.5 | −4.38 | **−5.26** | −6.13 | **−63** |

Turning yojimbo into a NAS is about €5/month cheaper than running it as a GPU
worker, mostly because the GTX 1070 goes away (it averaged 30 W at the card).

### Share of the bill (NAS setup)

| Device | €/month | Share |
|---|---|---|
| bahamut | 14.89 | 34 % |
| yojimbo (NAS) | 9.20 | 21 % |
| control planes (valefor + ifrit + shiva) | 10.73 | 25 % |
| gateway + storage | 5.04 | 12 % |
| network | 3.50 | 8 % |

## Where to save

1. **bahamut is a third of the bill.** It was on 100 % of the last 7.7 days.
   Its R9700 averages 37 W, but its 10th percentile is 14 W, so most of that
   is model work or the card holding a loaded model. Running bahamut 8 h/day
   instead of 24 h saves about **€10/month**. The cluster already supports
   this: workers can be off (see CLAUDE.md).
2. **Remove the GTX 1070 from yojimbo** when it becomes the NAS (already counted
   above).
3. **Spin down the NAS disks** when idle: ~€0.50–0.70/month per disk, only
   worthwhile if the NAS is idle for hours at a time.
4. **Measure with a smart plug** before optimising further: the estimated
   parts (boards, PSUs, switches) are about half of the total.
