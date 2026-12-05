# Radtel RT-730 APRS

**by SP2KMO**

An add-on for the stock **Radtel RT-730** firmware (`730Step improvement.BIN`, version **v250731**) that adds **APRS** to the radio: position beacon transmission, a setup menu for callsign and position, and an **APRS receiver/decoder** with a station list and a pop-up notification on the main screen.

Tested on the radio (beacon TX, setup menu, RX decoding).

| Station list (Menu → APRS RX) | Pop-up on the main screen |
|---|---|
| ![station list](docs/img/rx_list.png) | ![pop-up](docs/img/rx_popup.png) |

*(emulator screenshots with test frames)*

---

## Features

### APRS beacon (TX)
- A long press of a PF key assigned to **TONE** transmits an APRS position frame on the current channel (e.g. 144.800 MHz).
- Frame: `CALL-SSID>APZ730,WIDE1-1,WIDE2-1:!DDMM.mmN/DDDMM.mmE[RT-730`
- Bell 202 AFSK (1200/2200 Hz, 1200 baud) generated with the BK4819 tone generator and timed by the MCU's Timer0; CRC-16/X.25, bit stuffing, NRZI.

### "APRS" menu (item 11, formerly *Scramble*)
- While browsing the menu it shows `CALL-SSID`.
- **MENU** opens the `APRS SETUP` screen: **CALL** (6 characters), **SSID** (00–15), **LAT** `DDMM.mmN/S`, **LON** `DDDMM.mmE/W`.
- ▲/▼ or the knob change the character; digit keys enter a digit and advance; **MENU** moves to the next position and **saves** on the last one; **EXIT** goes back, or leaves without saving from the first position.
- Settings are stored in EEPROM (address 0x1F80) and loaded at power-on.
- **The default callsign is SP2KMO-7 — enter your own callsign before transmitting!**

### APRS receive (RX)
- The decoder runs in the background all the time. Every received frame with a valid FCS is shown for **8 s** at the bottom of the main screen: `RX:` + callsign + the beginning of the packet text.
- **Menu → "APRS RX"** (item 12, formerly *DQT Hop*) shows the last heard callsign; **MENU** opens the list of the **last 4 stations** (newest on top, no duplicates, up to 49 characters of text each) with a packet counter. The list updates live. **EXIT** returns.
- Small 5×7 font (26 columns × 16 lines).
- Reception uses the built-in FSK modem of the **BK4819** as a Bell 202 bit slicer; HDLC/AX.25 decoding and the CRC check are done in software.

### Side effects
- The *Scramble* and *DQT Hop* settings are no longer reachable from the menu (their stored values are kept).
- The stock firmware's own FSK data receiver is disabled (it cannot run together with the APRS decoder). DTMF works as before.

---

## Flashing

Ready-to-flash image: [`release/RT730_T7_APRS_RX_250731.BIN`](release/RT730_T7_APRS_RX_250731.BIN)
(62,102 bytes, SHA-256 `389dd7fae4608f1e4a6aa67cb101eca6d4cdfb7711fa9cb36d7c55e17e64ec61`).

1. Programming cable (see below) on a port **COM1–COM9** — the updater does not list higher port numbers; renumber the port in Device Manager if needed.
2. Run the vendor's `RT730 Update tool.exe` (shipped with the Radtel firmware package). Gear icon "端口" → select the port; "文件导入" → select the `.BIN` file.
3. With the radio **off**, click "开始烧写", then hold **MONI** and switch the radio on.
4. To go back to stock, flash the original `730Step improvement.BIN` the same way.

> The bootloader does not verify the image. Flash at your own risk and keep the original firmware file.
> Writing settings with an older CHIRP image may overwrite the APRS configuration (it falls back to defaults).

### Programming cable (DIY)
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

Requires **SDCC** (`sdas8051`, `sdld`) and Python 3. Tests also need `numpy`, `soundfile`, `Pillow` and optionally Dire Wolf (`atest`).

```sh
./tools/build.sh                                         # src/aprs.asm -> build/aprs.bin, build/aprs.sym
python3 tools/patch.py "730Step improvement.BIN" build/RT730_APRS.BIN
```

`tools/patch.py` checks the SHA-256 of the original image, applies all patches and appends the add-on code after the end of the image (0xE330). It also checks that the image stays below the bootloader area (0xF800). The result is byte-for-byte identical to the file in `release/`.

The original firmware is not included in this repository — get it from the manufacturer.

### Tests (8051 emulator)
```sh
python3 test/test_t5.py build/RT730_APRS.BIN   # TX (decoded with atest), setup editor, EEPROM, boot
python3 test/test_t7.py build/RT730_APRS.BIN   # RX: BK4819 FSK model + ST7735 LCD model -> build/rx_*.png
```

## Repository layout
```
src/aprs.asm         the whole add-on (sdas8051)
tools/build.sh       assembler script
tools/patch.py       applies the patches to the original image
test/emu51.py        small 8051 emulator with firmware stubs
test/dis51.py        8051 disassembler
test/test_t5.py      TX / menu tests
test/test_t7.py      RX / display tests
test/aprs_frame.py   AX.25 frame and tone stream generator
docs/NOTES.md        technical notes: firmware map, hooks, memory
release/             ready-to-flash image
```

## Hardware
Board HW-GP3288BKLCDPCB2.1, MCU **SinOne TA3782F** (8051), RF chip **BK4819**, EEPROM 24C64, SPI flash P25Q16H, LCD ST7735S 160×128.

## Credits and third-party licenses
- The BK4819 FSK modem setup for APRS reception and the HDLC receiver logic follow **[nsnw/uv-k5-aprs](https://github.com/nsnw/uv-k5-aprs)** (K5-APRS by Andy Smith VE6LY, Apache-2.0).
- 5×7 font: **Adafruit GFX Library** `glcdfont.c`, © 2012 Adafruit Industries, BSD license — see [THIRD_PARTY.md](THIRD_PARTY.md).
- The Radtel RT-730 and its original firmware are the property of their manufacturer. This repository contains the add-on and the tools to apply it, plus a ready-made image for convenience.

73 de SP2KMO
