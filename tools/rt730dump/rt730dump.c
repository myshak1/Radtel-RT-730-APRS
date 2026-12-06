/*
 * RT730dump - receives the SPI flash dump sent by the RT-730 APRS firmware
 * (APRS RX list -> key 7 -> MENU) over the programming cable.
 * by SP2KMO
 *
 * Stream: "RT730DMP", JEDEC id[3], size[3] (big endian),
 *         blocks: 5A A5 addr[3] data[128] sum16[2] (sum of addr + data bytes),
 *         "END!"
 *
 * Resume: received blocks are remembered in output.bin.map; running again
 *         (radio started from any address) only fills the missing blocks.
 *
 * Usage:  RT730dump.exe [COMn] [output.bin]
 *         RT730dump.exe --file stream.bin [output.bin]   (test mode)
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#ifdef _WIN32
#include <windows.h>
#endif

#define BLK 128
#define BAUD 38400

static FILE *in_file;
static long comm_errors;
#ifdef _WIN32
static HANDLE hcom = INVALID_HANDLE_VALUE;
static char port_name[32];
static int open_port(const char *name);
static int fail_run;
#endif

/* returns byte, -1 on timeout (about 1 s) */
static int rd(void)
{
    if (in_file) {
        int c = fgetc(in_file);
        return c == EOF ? -2 : c;
    }
#ifdef _WIN32
    unsigned char b;
    DWORD n = 0;
    if (!ReadFile(hcom, &b, 1, &n, NULL)) {
        DWORD err = 0;
        ClearCommError(hcom, &err, NULL);
        comm_errors++;
        Sleep(100);
        if (++fail_run >= 20) {          /* port broken: reopen it */
            CloseHandle(hcom);
            Sleep(1000);
            open_port(port_name);
            fail_run = 0;
        }
        return -1;
    }
    fail_run = 0;
    if (n != 1) return -1;
    return b;
#else
    return -2;
#endif
}

#ifdef _WIN32
static int open_port(const char *name)
{
    char path[64];
    snprintf(path, sizeof path, "\\\\.\\%s", name);
    snprintf(port_name, sizeof port_name, "%s", name);
    hcom = CreateFileA(path, GENERIC_READ | GENERIC_WRITE, 0, NULL, OPEN_EXISTING, 0, NULL);
    if (hcom == INVALID_HANDLE_VALUE) return 0;
    DCB dcb;
    memset(&dcb, 0, sizeof dcb);
    dcb.DCBlength = sizeof dcb;
    GetCommState(hcom, &dcb);
    dcb.BaudRate = BAUD;
    dcb.ByteSize = 8;
    dcb.Parity = NOPARITY;
    dcb.StopBits = ONESTOPBIT;
    dcb.fBinary = TRUE;
    dcb.fParity = FALSE;
    dcb.fOutxCtsFlow = FALSE;
    dcb.fOutxDsrFlow = FALSE;
    dcb.fDtrControl = DTR_CONTROL_ENABLE;
    dcb.fRtsControl = RTS_CONTROL_ENABLE;
    dcb.fOutX = FALSE;
    dcb.fInX = FALSE;
    dcb.fNull = FALSE;
    dcb.fAbortOnError = FALSE;
    if (!SetCommState(hcom, &dcb)) return 0;
    COMMTIMEOUTS to;
    memset(&to, 0, sizeof to);
    to.ReadIntervalTimeout = 0;
    to.ReadTotalTimeoutConstant = 1000;
    SetCommTimeouts(hcom, &to);
    SetupComm(hcom, 65536, 4096);
    PurgeComm(hcom, PURGE_RXCLEAR | PURGE_TXCLEAR);
    return 1;
}

static void list_ports(void)
{
    int any = 0;
    printf("Available ports:");
    for (int i = 1; i <= 64; i++) {
        char name[16], path[32];
        snprintf(name, sizeof name, "COM%d", i);
        snprintf(path, sizeof path, "\\\\.\\%s", name);
        HANDLE h = CreateFileA(path, GENERIC_READ, 0, NULL, OPEN_EXISTING, 0, NULL);
        if (h != INVALID_HANDLE_VALUE) { printf(" %s", name); any = 1; CloseHandle(h); }
        else if (GetLastError() == ERROR_ACCESS_DENIED) { printf(" %s(busy)", name); any = 1; }
    }
    if (!any) printf(" none found");
    printf("\n");
}
#endif

static void pause_exit(int code)
{
#ifdef _WIN32
    if (!in_file) {
        printf("\nPress Enter to close...");
        fflush(stdout);
        getchar();
    }
#endif
    exit(code);
}

static int rd_wait(int seconds)
{
    time_t t0 = time(NULL);
    for (;;) {
        int c = rd();
        if (c != -1) return c;
        if (time(NULL) - t0 >= seconds) return -1;
    }
}

static void save(const char *out, const unsigned char *img, const unsigned char *got, long size)
{
    char mapname[300];
    FILE *f = fopen(out, "wb");
    if (f) { fwrite(img, 1, size, f); fclose(f); }
    snprintf(mapname, sizeof mapname, "%s.map", out);
    f = fopen(mapname, "wb");
    if (f) { fwrite(got, 1, size / BLK, f); fclose(f); }
}

static void report(const unsigned char *img, const unsigned char *got, long size, FILE *rep)
{
    FILE *outs[2] = { stdout, rep };
    for (int k = 0; k < 2; k++) {
        FILE *o = outs[k];
        if (!o) continue;
        fprintf(o, "\n64 KB blocks (%% of bytes = 0xFF, i.e. erased):\n");
        for (long b = 0; b < size; b += 0x10000) {
            long ff = 0, miss = 0;
            for (long i = b; i < b + 0x10000 && i < size; i++) {
                if (!got[i / BLK]) { miss++; continue; }
                if (img[i] == 0xFF) ff++;
            }
            fprintf(o, "  %06lX  %5.1f%% FF%s\n", b, 100.0 * ff / 0x10000,
                    miss ? "  (some blocks missing)" : "");
        }
        fprintf(o, "\nErased 4 KB sectors (all 0xFF), as ranges:\n");
        long start = -1, total = 0;
        for (long s = 0; s <= size; s += 0x1000) {
            int empty = 0;
            if (s < size) {
                empty = 1;
                for (long i = s; i < s + 0x1000; i++)
                    if (!got[i / BLK] || img[i] != 0xFF) { empty = 0; break; }
            }
            if (empty && start < 0) start = s;
            if (!empty && start >= 0) {
                fprintf(o, "  %06lX - %06lX  (%ld KB)\n", start, s - 1, (s - start) / 1024);
                total += s - start;
                start = -1;
            }
        }
        fprintf(o, "Total erased: %ld KB of %ld KB\n", total / 1024, size / 1024);
    }
}

int main(int argc, char **argv)
{
    const char *port = NULL, *out = "flash.bin";
    char buf[32];
    printf("RT730dump by SP2KMO - RT-730 SPI flash dump receiver (%d 8N1)\n\n", BAUD);

    if (argc >= 3 && strcmp(argv[1], "--file") == 0) {
        in_file = fopen(argv[2], "rb");
        if (!in_file) { printf("Cannot open %s\n", argv[2]); return 1; }
        if (argc >= 4) out = argv[3];
    } else {
        if (argc >= 2) port = argv[1];
        if (argc >= 3) out = argv[2];
#ifdef _WIN32
        if (!port) {
            list_ports();
            printf("COM port (e.g. COM5): ");
            fflush(stdout);
            if (!fgets(buf, sizeof buf, stdin)) return 1;
            buf[strcspn(buf, "\r\n ")] = 0;
            if (buf[0] >= '0' && buf[0] <= '9') { char t[32]; snprintf(t, sizeof t, "COM%s", buf); strcpy(buf, t); }
            port = buf;
        }
        if (!open_port(port)) { printf("Cannot open %s (in use? wrong number?)\n", port); pause_exit(1); }
        printf("Listening on %s. Now on the radio: Menu -> APRS RX -> MENU, key 7, then MENU.\n", port);
#else
        printf("Serial ports are supported on Windows only; use --file.\n");
        return 1;
#endif
    }

    /* wait for magic */
    const char *magic = "RT730DMP";
    int m = 0;
    time_t t0 = time(NULL);
    while (magic[m]) {
        int c = rd();
        if (c == -2) { printf("No header found.\n"); pause_exit(1); }
        if (c < 0) {
            if (time(NULL) - t0 > 300) { printf("Nothing received for 5 minutes.\n"); pause_exit(1); }
            continue;
        }
        if (c == magic[m]) m++;
        else m = (c == magic[0]) ? 1 : 0;
    }
    unsigned char hdr[6];
    for (int i = 0; i < 6; i++) {
        int c = rd_wait(5);
        if (c < 0) { printf("Header cut off.\n"); pause_exit(1); }
        hdr[i] = (unsigned char)c;
    }
    long size = ((long)hdr[3] << 16) | ((long)hdr[4] << 8) | hdr[5];
    printf("Header OK. JEDEC id %02X %02X %02X, size %ld bytes (%ld KB)\n",
           hdr[0], hdr[1], hdr[2], size, size / 1024);
    if (size <= 0 || size > 0x1000000 || size % BLK) { printf("Bad size.\n"); pause_exit(1); }

    unsigned char *img = malloc(size);
    unsigned char *got = calloc(size / BLK, 1);
    if (!img || !got) { printf("Out of memory.\n"); pause_exit(1); }
    memset(img, 0xFF, size);

    long nblk = size / BLK, good = 0, bad = 0, newb = 0;
    {   /* resume: load previous image + map */
        char mapname[300];
        snprintf(mapname, sizeof mapname, "%s.map", out);
        FILE *fi = fopen(out, "rb"), *fm = fopen(mapname, "rb");
        if (fi && fm && fread(img, 1, size, fi) == (size_t)size && fread(got, 1, nblk, fm) == (size_t)nblk) {
            for (long b = 0; b < nblk; b++) if (got[b]) good++;
            printf("Resuming: %ld of %ld blocks already in %s, only missing ones will be added.\n", good, nblk, out);
        } else {
            memset(img, 0xFF, size);
            memset(got, 0, nblk);
        }
        if (fi) fclose(fi);
        if (fm) fclose(fm);
    }
    int last_pct = -1, ended = 0;
    unsigned char e4[4] = { 0 };
    t0 = time(NULL);
    while (!ended) {
        if (good == nblk && !ended) { printf("\nAll blocks received.\n"); break; }
        int c = rd_wait(60);
        if (c < 0) { printf("\nTimeout: no data for 60 s.\n"); break; }
        /* look for block sync 5A A5 or the END! marker */
        e4[0] = e4[1]; e4[1] = e4[2]; e4[2] = e4[3]; e4[3] = (unsigned char)c;
        if (memcmp(e4, "END!", 4) == 0) { ended = 1; break; }
        if (c != 0x5A) continue;
        c = rd_wait(5);
        if (c != 0xA5) { e4[3] = (unsigned char)(c < 0 ? 0 : c); continue; }
        unsigned char rec[3 + BLK + 2];
        int ok = 1;
        for (int i = 0; i < (int)sizeof rec; i++) {
            int x = rd_wait(5);
            if (x < 0) { ok = 0; break; }
            rec[i] = (unsigned char)x;
        }
        if (!ok) { bad++; continue; }
        unsigned sum = 0;
        for (int i = 0; i < 3 + BLK; i++) sum += rec[i];
        sum &= 0xFFFF;
        unsigned want = ((unsigned)rec[3 + BLK] << 8) | rec[3 + BLK + 1];
        long addr = ((long)rec[0] << 16) | ((long)rec[1] << 8) | rec[2];
        if (sum != want || addr % BLK || addr >= size) { bad++; continue; }
        memcpy(img + addr, rec + 3, BLK);
        if (!got[addr / BLK]) {
            got[addr / BLK] = 1; good++; newb++;
            if (newb % 512 == 0) save(out, img, got, size);
        }
        int pct = (int)(100 * (addr + BLK) / size);
        if (pct != last_pct) {
            long el = (long)(time(NULL) - t0);
            printf("\r  %06lX  %3d%%  %ld:%02ld  have %ld/%ld  bad %ld  port errors %ld   ",
                   addr, pct, el / 60, el % 60, good, nblk, bad, comm_errors);
            fflush(stdout);
            last_pct = pct;
        }
    }
    printf("\n\nHave %ld of %ld blocks (%ld new this run), %ld bad, %ld port errors. %s\n", good, nblk, newb, bad,
           comm_errors, ended ? "End marker received." : "No end marker.");

    save(out, img, got, size);
    printf("Saved %s (+ .map; missing blocks filled with 0xFF).\n", out);

    char repname[260];
    snprintf(repname, sizeof repname, "%s.txt", out);
    FILE *rep = fopen(repname, "w");
    if (rep) {
        fprintf(rep, "RT730dump report\nJEDEC id %02X %02X %02X, size %ld\nblocks %ld/%ld, bad %ld, end marker %s\n",
                hdr[0], hdr[1], hdr[2], size, good, nblk, bad, ended ? "yes" : "no");
        if (good < nblk) {
            fprintf(rep, "\nMissing blocks:\n");
            for (long b = 0; b < nblk; b++) if (!got[b]) fprintf(rep, "  %06lX\n", b * BLK);
        }
    }
    report(img, got, size, rep);
    if (rep) { fclose(rep); printf("\nReport saved to %s\n", repname); }
    if (good < nblk) {
        long first = 0;
        while (first < nblk && got[first]) first++;
        printf("\nSome blocks are missing (first at %06lX). Run RT730dump.exe again and on the radio\n"
               "set the start with UP/DOWN to %06lX before MENU: only missing blocks are added.\n",
               first * BLK, (first * BLK) & ~0xFFFFL);
    } else {
        printf("\nComplete. Send %s and %s.txt.\n", out, out);
    }
    pause_exit(good == nblk ? 0 : 2);
    return 0;
}
