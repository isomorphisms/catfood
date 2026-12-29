/*
 * Standalone Windows x64 runtime check for a future Cat Food target.
 * Only reads SYSTEM_INFO and writes to standard output. No provisioning.
 * Normal build with a Windows x64 C compiler: compile this file as a console app.
 * For the freestanding build, define FREESTANDING_WIN64, use the Microsoft
 * x64 calling convention, link to kernel32 and set the entry point to probe_start.
 */
#if defined(FREESTANDING_WIN64)
typedef unsigned int DWORD;
typedef void *HANDLE;
typedef struct {
    unsigned short wProcessorArchitecture, wReserved;
    DWORD dwPageSize;
    void *lpMinimumApplicationAddress, *lpMaximumApplicationAddress;
    unsigned long long dwActiveProcessorMask;
    DWORD dwNumberOfProcessors, dwProcessorType, dwAllocationGranularity;
    unsigned short wProcessorLevel, wProcessorRevision;
} SYSTEM_INFO;
_Static_assert(sizeof(SYSTEM_INFO) == 48, "Win64 SYSTEM_INFO");
_Static_assert(__builtin_offsetof(SYSTEM_INFO, dwNumberOfProcessors) == 32, "Win64 layout");
#define STD_OUTPUT_HANDLE ((DWORD)-11)
#define PROCESSOR_ARCHITECTURE_AMD64 9
extern void GetNativeSystemInfo(SYSTEM_INFO *);
extern HANDLE GetStdHandle(DWORD);
extern int WriteFile(HANDLE, const void *, DWORD, DWORD *, void *);
extern _Noreturn void ExitProcess(DWORD);
#elif defined(_WIN64) && (defined(__x86_64__) || defined(_M_X64))
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#error Compile for 64-bit x86 Windows
#endif

static char *append_text(char *destination, const char *source)
{
    while (*source) *destination++ = *source++;
    return destination;
}

static char *append_decimal(char *destination, DWORD value)
{
    char reversed_digits[10];
    unsigned count = 0;
    do {
        reversed_digits[count++] = (char)('0' + value % 10);
        value /= 10;
    } while (value);
    while (count) *destination++ = reversed_digits[--count];
    return destination;
}

static int run_probe(void)
{
    SYSTEM_INFO info;
    char line[160];
    char *end = line;
    DWORD length, written = 0;
    GetNativeSystemInfo(&info);
    int valid = info.wProcessorArchitecture == PROCESSOR_ARCHITECTURE_AMD64 &&
                info.dwNumberOfProcessors != 0 && info.dwPageSize != 0;
    end = append_text(end, valid ? "PASS windows-x64" : "FAIL windows-x64");
    end = append_text(end, "  architecture=");
    end = append_decimal(end, info.wProcessorArchitecture);
    end = append_text(end, "  logical_processors=");
    end = append_decimal(end, info.dwNumberOfProcessors);
    end = append_text(end, "  page_bytes=");
    end = append_decimal(end, info.dwPageSize);
    end = append_text(end, "\r\n");
    length = (DWORD)(end - line);
    if (!WriteFile(GetStdHandle(STD_OUTPUT_HANDLE), line, length, &written, 0)
            || written != length) return 2;
    return valid ? 0 : 1;
}

#ifdef FREESTANDING_WIN64
void probe_start(void)
{
    ExitProcess((DWORD)run_probe());
}
#else
int main(void)
{
    return run_probe();
}
#endif
