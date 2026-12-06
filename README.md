# Radtel RT-730 APRS

**by SP2KMO**

A modified firmware for the **Radtel RT-730** handheld. It is the stock Radtel firmware **v250731** (`730Step improvement.BIN`, "8.33k Step improvement", 2025-07-31) with an add-on written in 8051 assembly. The add-on gives the radio:

- **APRS**: position beacon transmission, a setup screen for callsign and position, and an APRS receiver/decoder with a list of heard stations;
- **a new menu**: an icon grid of categories (in the style of the Kenwood TH-D75), lists with the current values, and new screens for changing values;
- **an FM broadcast radio icon** in the menu.

All stock functions of the radio stay as they were. The start screen shows "by SP2KMO" under the Radtel logo. Version **v1.2** has been tested on the radio.

<table>
<tr>
<td><img src="docs/img/menu_grid.jpg" width="260" alt="Icon menu"></td>
<td><img src="docs/img/list_tones.jpg" width="260" alt="Category list"></td>
<td><img src="docs/img/editor_txpower.jpg" width="260" alt="TX power editor"></td>
</tr>
<tr>
<td align="center">Menu: icon grid</td>
<td align="center">Category with current values</td>
<td align="center">Changing a value (TX power)</td>
</tr>
<tr>
<td><img src="docs/img/menu_grid_aprs.jpg" width="260" alt="APRS icon selected"></td>
<td><img src="docs/img/list_aprs.jpg" width="260" alt="APRS category"></td>
<td><img src="docs/img/aprs_setup.jpg" width="260" alt="APRS setup"></td>
</tr>
<tr>
<td align="center">APRS category selected</td>
<td align="center">APRS: setup and receiver</td>
<td align="center">APRS SETUP: callsign and position</td>
</tr>
</table>

---

## Installation

You need:
- a **programming cable** (the one supplied with the radio, or the DIY cable described below) and its driver;
- the **Radtel firmware update program** for the RT-730 (Windows) — get it from the official Radtel download page:
  **https://www.radtels.com/pages/software-download** → section *RT-730* (firmware packages, programming software, cable driver *13-3*).
  The update program's window is in Chinese; the buttons are explained below;
- the two files from the [latest release](../../releases/latest) (also in the [`release/`](release) folder):

| Step | File | What it does |
|---|---|---|
| 1 | `RT730-APRS-v1.2-STEP1-installer.BIN` | writes the icons and the small font to the radio's 2 MB data memory (SPI flash) |
| 2 | `RT730-APRS-v1.2-STEP2-firmware.BIN` | the firmware itself |

The icons and the font do not fit in the processor's memory, so they are stored in the radio's separate data memory. Only the installer can write them there. **Step 1 is needed once** (and again only when a release says "requires the installer"). Later firmware updates are just step 2.

### How to flash a file
1. Connect the cable to a port **COM1–COM9** (the update program does not list higher numbers; renumber the port in Windows Device Manager if needed).
2. Start the update program. Gear icon **"端口" (Port)** → select the COM port. **"文件导入" (Import file)** → select the `.BIN` file.
3. With the radio **switched off**, click **"开始烧写" (Start flashing)**, then hold **MONI** and switch the radio on. Wait until the program reports the end.

### Step 1 — installer
1. Flash `RT730-APRS-v1.2-STEP1-installer.BIN`.
2. The radio starts with the **ASSET INSTALLER** screen. Press **MENU** (write). After a few seconds it shows **"OK, verified."** and **"Now flash firmware"**. If it shows **"ERROR"**, switch the radio off and on and press MENU again.
3. This image is the stock firmware plus the installer, so the radio works normally after **EXIT**, but without the new functions.

### Step 2 — firmware
1. Flash `RT730-APRS-v1.2-STEP2-firmware.BIN`.
2. Open the menu with **MENU**. If the icons or the small letters look wrong (white squares, rectangles instead of letters), step 1 was skipped or failed — repeat it.
3. **Enter your own callsign in APRS → APRS setup before transmitting.** The default is SP2KMO-7.

### Back to stock
Flash the original `730Step improvement.BIN` (from the Radtel page) the same way. The data written by the installer stays in an unused area of the data memory and does not disturb the stock firmware.

> The bootloader does not verify the image. Flash at your own risk and keep the original firmware file.
> Writing settings with an older CHIRP image may overwrite the APRS configuration (it falls back to defaults).

---

## The new menu

**MENU** opens the icon grid. ▲/▼ or the knob move the yellow frame, **MENU** opens the category, **EXIT** goes back / leaves the menu. The digit keys **1–9** open a category directly.

| # | Icon | Items |
|---|---|---|
| 1 | Radio / TX | TX-POWER, SQL, WN, STEP, AM/FM, Offset, SD, TDR, TX-SEL, TOT, TX Delay, Busy Lock |
| 2 | Tones/codes | RT-CTCSS/DCS, T-CTCSS/DCS, STE, Roger, ANI, ID CODE, PTT ID, TX Speed |
| 3 | Channels | CH name, Name edit, STOR CH, DEL CH, Scan Mode |
| 4 | Audio / VOX | Beep, Voice, VOX-GAIN, VOX Delay, Warn Type, FM DualWatch |
| 5 | Display | BackLight, RX LCD, TX LCD |
| 6 | Keys / lock | PF1-Short, PF1-Long, PF2-Short, PF2-Long, AUTO Lock |
| 7 | APRS | APRS setup, APRS RX |
| 8 | FM Radio | switches the FM broadcast radio on/off (no list) |
| 9 | System | Power Save, Language |

- A category shows each item with its **current value**. **MENU** opens the item.
- **Changing a value** — all items have the same screen: the item name in a red bar, the value in the middle, and below it:
  - a **level bar** for levels: TX-POWER (Low/Mid/High), SQL 0–9, TOT, VOX-GAIN, VOX Delay, TX Delay, TX Speed;
  - a **switch** with the option names for 2–3 options (Wide|Narrow, OFF|ON, FM|AM, …);
  - a **position indicator** for longer lists (STEP, Roger, BackLight, PF keys, …).

  ▲/▼ or the knob change the value, **MENU** saves, **EXIT** cancels.
- CTCSS/DCS, Offset, Name edit, STOR/DEL CH and ID CODE use the stock editors in the new look.
- **STEP, Offset and SD** can be changed only in **VFO mode**, and **Name edit** only in **channel mode** (this is how the stock firmware works). In the other mode the radio shows "VFO mode only" / "CH mode only"; any key goes back.
- The menu item names are always in English.

## FM broadcast radio
- **Menu → FM Radio** (or key **8** in the icon grid) switches the FM radio on; doing it again switches it off.
- **EXIT** on the main screen switches the FM radio off (stock: long press of **0**, or a PF key set to *Radio* — these still work).
- **Audio / VOX → FM DualWatch** (stock name *FM-RX*): when **ON**, the radio keeps listening to the current channel while the FM radio plays, and a signal on the channel interrupts the FM radio. The signal is detected by the squelch, so with **SQL 0** (squelch always open) the channel is not watched during FM; set SQL to 1 or more to use DualWatch.

## APRS

### Beacon (TX)
- A long press of a PF key assigned to **TONE** transmits an APRS position frame on the current channel (e.g. 144.800 MHz).
- Frame: `CALL-SSID>APZ730,WIDE1-1,WIDE2-1:!DDMM.mmN/DDDMM.mmE[RT-730`
- Bell 202 AFSK (1200/2200 Hz, 1200 baud) generated with the BK4819 tone generator, timed by the MCU's Timer0; CRC-16/X.25, bit stuffing, NRZI.

### APRS setup
- **Menu → APRS → APRS setup** shows `CALL-SSID`; **MENU** opens the `APRS SETUP` screen: **CALL** (6 characters), **SSID** (00–15), **LAT** `DDMM.mmN/S`, **LON** `DDDMM.mmE/W`.
- ▲/▼ or the knob change the character; digit keys enter a digit and advance; **MENU** moves to the next position and **saves** on the last one; **EXIT** goes back, or leaves without saving from the first position.
- Stored in EEPROM (address 0x1F80) and loaded at power-on.

### Receiver (RX)
- The decoder runs in the background all the time; every frame with a valid checksum is stored. The main screen is not touched.
- **Menu → APRS → APRS RX** shows the last heard callsign; **MENU** opens the list of the **last 4 stations** (newest on top, no duplicates, up to 49 characters of text each) with a packet counter. The list updates live. **EXIT** returns.
- Reception uses the FSK modem of the **BK4819** as a Bell 202 bit slicer; HDLC/AX.25 decoding and the checksum are done in software.

### Side effects
- The stock *Scramble* and *DQT Hop* items are replaced by *APRS setup* and *APRS RX* (their stored values are kept).
- The stock firmware's FSK data receiver (frequency copy between two radios) is removed — it cannot run together with the APRS decoder. DTMF works as before.

## Data memory dump (optional tool)
In **APRS RX**, press **MENU**, then **7**: the radio sends the whole 2 MB data memory (SPI flash) over the programming cable (38400 baud), read-only. ▲/▼ choose the start address, **MENU** starts. On the PC run [`tools/rt730dump/RT730dump.exe`](tools/rt730dump) `COMn flash.bin` — it resumes after interruptions.

---

## Programming cable (DIY)
Kenwood K connector (2.5 mm + 3.5 mm), **3.3 V** USB-UART adapter:

| Radio plug | Function | USB-UART |
|---|---|---|
| 2.5 mm sleeve and 3.5 mm sleeve | ground | GND |
| 2.5 mm ring | data from radio | RXD |
| 3.5 mm ring | data to radio | TXD |
| — | — | VCC not connected |

Note: common "Baofeng" cables are wired differently (on the RT-730 the 3.5 mm sleeve is ground).

---

## Building from source

Requires **SDCC** (`sdas8051`, `sdld`) and Python 3 with `Pillow` (icons). The original firmware is not included — download `730Step improvement.BIN` from the Radtel page.

```sh
./tools/build.sh                                                  # src/aprs.asm -> build/aprs.bin, build/aprs.sym
python3 tools/patch.py "730Step improvement.BIN" build/RT730_APRS.BIN
./tools/build_installer.sh "730Step improvement.BIN" build/RT730_INSTALLER.BIN
```

`tools/patch.py` checks the SHA-256 of the original image, applies the patches, places code in unreachable parts of the stock firmware and after its end (0xE330), and checks that nothing reaches the bootloader area (0xF800). The results are byte-for-byte identical to the files in `release/`:

| File | SHA-256 |
|---|---|
| `RT730-APRS-v1.2-STEP1-installer.BIN` | `f92a7327bd875219542690ff760e72328e55ef13c840695a7a3def507528be93` |
| `RT730-APRS-v1.2-STEP2-firmware.BIN` | `7726e304e1eb5b6f8e002d9fde3fdaf30da1eaa1553499838c8dc3b3dc35c146` |

### Tests (8051 emulator)
Tests also need `numpy`, `soundfile` and optionally Dire Wolf (`atest`). Set `RT730_FLASH` to a dump of the radio's data memory for tests that draw the stock text; without it an erased memory is assumed.

```sh
python3 test/test_t5.py build/RT730_APRS.BIN          # APRS TX (decoded with atest), setup editor, EEPROM, boot
python3 test/test_t7.py build/RT730_APRS.BIN          # APRS RX: BK4819 FSK model + LCD model
python3 test/test_t13_save.py build/RT730_APRS.BIN    # value editors: change, save, cancel on all items
python3 test/test_t14.py build/RT730_APRS.BIN         # icon grid, FM radio, messages -> build/t14_screens.png
python3 test/test_installer.py build/RT730_INSTALLER.BIN
```

## Repository layout
```
src/aprs.asm               the add-on (sdas8051)
src/installer.asm          the data installer
tools/build.sh             assembler script
tools/patch.py             applies the add-on to the original image
tools/build_installer.sh   builds the installer image (data pack stored RLE-compressed)
tools/assets/              icons (drawn by make_icons.py), 5x7 font, data pack builder
tools/rt730dump/           data memory dump receiver for Windows
test/                      8051 emulator, disassembler and tests
docs/NOTES.md              technical notes: firmware map, hooks, memory
docs/img/                  photos
release/                   ready-to-flash images
```

## Hardware
Board HW-GP3288BKLCDPCB2.1, MCU **SinOne TA3782F** (8051), RF chip **BK4819**, EEPROM 24C64, SPI flash P25Q16H (2 MB), LCD ST7735S 160×128.

## Credits and third-party licenses
- The BK4819 FSK modem setup for APRS reception and the HDLC receiver logic follow **[nsnw/uv-k5-aprs](https://github.com/nsnw/uv-k5-aprs)** (K5-APRS by Andy Smith VE6LY, Apache-2.0).
- 5×7 font: **Adafruit GFX Library** `glcdfont.c`, © 2012 Adafruit Industries, BSD license — see [THIRD_PARTY.md](THIRD_PARTY.md).
- Menu icons: own designs, drawn by `tools/assets/make_icons.py`.
- The Radtel RT-730 and its original firmware are the property of their manufacturer. This repository contains the add-on and the tools to apply it, plus ready-made images for convenience.

73 de SP2KMO
