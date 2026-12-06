# Technical notes — RT-730 firmware v250731

by SP2KMO

## Firmware image
- `730Step improvement.BIN`, version `:250731X` (2025-07-31), SHA-256 `358970c5aa86af42e4a722d11804dfb8779c3950a8fd6a5574a35025eee9a995`.
- Plain, unencrypted 8051 image from 0x0000, 58,160 bytes (ends at 0xE330). Keil C51, register bank 0, initial SP 0xC9, reset `LJMP 0xACD2`.
- Vectors: 0x0B Timer0 → 0x6BF4 (reload 0x63C0 at 4 MHz = 10 ms tick), 0x5B → 0x86E6, 0x7B → 0xDAA5.
- Application flash is safe up to **0xF7FF** (the last 2 KB hold the bootloader). The add-on occupies 0xE330–0xF1EE.

## Patches applied by `tools/patch.py`
| Address | Original | New | Purpose |
|---|---|---|---|
| 0x6F3C | `lcall 0xD07A` + 1000 ms delay | `lcall aprs_tx` + 1 ms | PF "TONE" → APRS beacon |
| 0xBF5F | `lcall 0xC8E0` | `lcall menu_enter` | MENU on item 11/12 → custom screens |
| 0x2B3E | `ljmp 0x2BCE` | `ljmp aprs_value` | value shown for item 11 |
| 0x2B41 | `ljmp 0x2BCE` | `ljmp aprs_rx_value` | value shown for item 12 |
| 0x7D7B | `lcall 0xE0CD` | `lcall boot_hook` | load APRS config, init RX |
| 0x7DFB | `lcall 0xE2A9` | `lcall main_hook` | main loop: RX service |
| 0x570F | `lcall 0xA693` | `lcall aprs_svc` | replaces the stock FSK receiver |
| 0xA4DE | `mov r7,#0x0C; lcall 0xBAA9` | `lcall dtmf_irq; nop; nop` | BK4819 IRQs through the shared handler, DTMF passed on |
| 0xDB5E | 3 × `mov` | `ljmp bkw_hook` | tracks BK4819 register writes made by the firmware |
| 0x0918 | "Scramble" | "APRS" | item 11 name |
| 0x0925 | "DQT Hop" | "APRS RX" | item 12 name |

### New menu and value editors
| Address | New | Purpose |
|---|---|---|
| 0xB94A | `lcall nm_browse` | menu keys → icon grid / item lists |
| 0x612A | `ljmp h_612a` | menu redraw → our screens |
| 0x29BF | `ljmp h_29bf` | item (value) screen → our editors: toggle, level bar, position cells |
| 0xB786 | `ljmp h_b786` | frame of the factory special editors → our frame (inside the new menu) |
| 0xDD03 | `ljmp h_dd03` | text: value capture (bit 27.3), yellow value text for the special editors |
| 0xE1A7 / 0xE274 / 0xE019 / 0x000E / 0xAB29 | `ljmp h_…` | LCD output skipped while capturing |
| 0x4162 | `sjmp 0x4158` | editor titles always English (the Chinese name table 0x06B0–0x0888 holds add-on code) |
| 0x5540 | `ljmp h_5540` | FM radio + DualWatch: no channel watch when SQL (XDATA 0x0249) = 0 (squelch always open would stop FM at once) |
| 0xB19D | `ljmp boot_by` | start screen: bold "by SP2KMO" bitmap under the logo, then the logo's 1.5 s delay |
| 0xB953 | `lcall ms_key` | main screen: EXIT turns the FM radio off (else 0x5350) |
| 0x0A0F | "FM DualWatch" | item 30 (was FM-RX): listen to the channel while the FM broadcast radio plays (XDATA 0x0242 bit3, tested at 0x5540) |
| 0x4080–0x4090, 0x2AD8, 0x2D09 | colours / position | editor title white on red at (4, 19); selected option black on yellow |

Code also lives in unreachable factory routines: 0x06B0–0x0888 (Chinese names), 0x612D–0x62BD (factory menu list, only reached through 0x612A), 0x9A3A–0x9AF3, 0xB4A4–0xB520, 0xBF28–0xBF8A, 0xA693–0xA729, 0xCFF6–0xD038 (see `tools/build.sh`).

Value editing (factory): option index XDATA 0x0C21, highest index 0x0AB8[item] (copied to RAM 0x4F), arrows → 0x15F2 → redraw 0x29BF, MENU → 0x8094 saves, EXIT → 0x7B3D. Refused by the firmware (0xC8E0): 7 STEP, 19 Offset, 20 SD in channel mode, 22 Name edit in VFO mode (mode byte XDATA 0x0242/0x0243 & 3) — the new menu shows "VFO mode only" / "CH mode only". FM broadcast radio on/off: PF function "Radio" 0x779E → 0xD7B4 (bit 0x2D.6); menu icon 7 calls it after leaving the menu. Factory special editors (kept): 9/10 CTCSS/DCS, 19 Offset, 22 Name edit, 31/32 STOR/DEL CH, 38 ID CODE.

## APRS reception
- BK4819 setup: REG_3F=0, REG_58=0x33C3, REG_72=0x3065, REG_5A=REG_5B=0xFEFE (sync word = NRZI image of 0x7E flags), REG_5C=0xAA30 (chip CRC off), REG_5D=0xFF00 (256 bytes). Arm: REG_59=0x4068, then 0x1068; REG_3F = 0x3002 | firmware mask (DTMF 0x0800).
- Interrupts: while REG_0C bit0 is set → write REG_02=0, read REG_02:
  - bit1 sync found → reset the decoder;
  - bit12 FIFO almost full → 4 × REG_5F (low byte of each word first, MSB first within a byte);
  - bit13 packet finished → re-arm;
  - bit11 DTMF → flag for the stock firmware code (0x0BD6 bit0).
- HDLC decoder: bit = (tone == previous tone); pattern 0x7E = flag (end of frame when 7 bits are pending, ≥17 bytes and a valid FCS); 0xFE = abort; `(pattern & 0xFC) == 0x7C` = stuffed bit; bytes LSB first; 190-byte buffer.
- Reconfiguration: when the firmware writes REG_3F/58–5D/72 (caught in `bkw_hook`) and REG_30 indicates RX (bit0=1, bit1=0); also after 5.12 s without sync or 2.56 s stuck in a packet.
- Time base: XDATA **0x0C3F**, a 10 ms counter incremented only in the Timer0 ISR.

## Add-on memory
- EEPROM 0x1F80, 27 bytes: `'A', 1, CALL[6], SSID[2 ASCII], LAT[8], LON[9]` (unused by the firmware: 0x1F70–0x1FEF).
- XDATA (the firmware uses up to 0x0C3F):
  - 0x0E00 config, 0x0E20 line buffer, 0x0E30–0x0E35 editor variables;
  - 0x0E36–0x0E39 small font colors, 0x0E3A/0x0E3C copies of REG_30/REG_3F written by the firmware;
  - 0x0E40–0x0EFF TX/RX frame, 0x0E80 TX tone buffer;
  - 0x0F00–0x0FEF station list, 4 × 60 bytes (call[10] + text[50]);
  - 0x0FF0–0x0FFF decoder state, counters, flags, MAGIC = 0x5A.

## Firmware routines used
| Address | Routine |
|---|---|
| 0xDB5E | BK4819 register write (R7 reg, R5:R3 value) |
| 0xBAA9 | BK4819 register read (R7 reg → R6 hi, R7 lo) |
| 0xD07A | enable the TX tone path |
| 0xE295 | watchdog kick |
| 0xE2A9 | watchdog kick on tick (first call of the main loop at 0x7DFB) |
| 0x58E7 | key scan → XDATA 0x0C25 |
| 0xDD03 | 8×16 text: R5 = x, RAM 0x56 = y, 0x57:58 fg, 0x59:5A bg, R3:R2:R1 pointer |
| 0x000E | fill: x from R7 to 159, y from R5, height R3, color RAM 0x56:0x55 |
| 0xE1A7 / 0xE274 | LCD command / data byte (R7); hardware SPI SFR 0xED (status) / 0xEE (data) |
| 0x7F7C | redraw main screen |
| 0xC686 / 0xCD7E | EEPROM read / write (within a 32-byte page) |
| 0xE0CD | load settings at power-on |
| 0xE302 | beep |
| 0xE148 | leave menu |
| 0x4097 → 0x2D55 | menu value line |

State bits: 0x26.4 menu, 0x25.1 value editing, 0x2B.0 other mode, 0x25.5 key handled.

## Keys (XDATA 0x0C25)
digits: code = digit + 1 (0x01 = '0', 0x02–0x0A = '1'–'9'), 0x0F `*`, 0x10 `#`, 0x0C MENU, 0x0E EXIT, 0x17/0x18 arrows, 0x1E/0x1F knob; side keys 0x11, 0x12, 0x13, 0x16, 0x20.

## Menu
0 Roger, 1 BackLight, 2 Power Save, 3 TX-POWER, 4 SQL, 5 Beep, 6 WN, 7 STEP, 8 TDR, 9 RT-CTCSS/DCS, 10 T-CTCSS/DCS, **11 APRS**, **12 APRS RX**, 13 Language, 14 TOT, 15 Busy Lock, 16 Scan Mode, 17 STE, 18 Voice, 19 Offset, 20 SD, 21 CH name, 22 Name edit, 23 RX LCD, 24 TX LCD, 25 AUTO Lock, 26 VOX-GAIN, 27 VOX Delay, 28 Warn Type, 29 TX-SEL, 30 FM-RX, 31 STOR CH, 32 DEL CH, 33–36 PF1/PF2 Short/Long, 37 ANI, 38 ID CODE, 39 PTT ID, 40 TX Delay, 41 TX Speed, 42 AM/FM.
EN names: 0x0889 + 13·i, CN: 0x06B0 + 11·i; jump tables 0x161E / 0x2B1D / 0x4822 (3 bytes per item).
