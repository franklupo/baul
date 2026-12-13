// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Corsinvest Srl
//
// launcher.c: on Windows, every name of baul's one program (clang.exe, ld.lld.exe, lld-link.exe,
// wasm-ld.exe, dsymutil.exe, ...) is a copy of this small program, which runs llvm.exe next to it as
// `llvm.exe <name> <arguments>` and gives back its exit code.
//
// Why not a hard link to llvm.exe: clang starts its cc1 as "<its own path> <its name> -cc1". On Linux
// and macOS its path resolves through the symbolic link to llvm, a command llvm knows; on Windows a
// hard link keeps the name clang.exe, and "clang.exe clang.exe -cc1" is not one. Started as
// `llvm.exe clang`, its path is llvm.exe, and cc1 is "llvm.exe clang -cc1".
//
// Built by recipes/host.sh with the package's own clang and mingw sysroot.

// Windows 10, the oldest baul targets: it has the job list attribute.
#define _WIN32_WINNT 0x0A00
#include <windows.h>

static void fail(const char *message) {
    DWORD written;
    WriteFile(GetStdHandle(STD_ERROR_HANDLE), message, lstrlenA(message), &written, NULL);
    ExitProcess(127);
}

// The command line without its first word, the program: Windows ends that word at the closing
// quote when it starts with one, else at the first space or tab. The rest keeps its leading blank.
static const wchar_t *arguments(const wchar_t *line) {
    if (*line == L'"') {
        line++;
        while (*line && *line != L'"') line++;
        return *line ? line + 1 : line;
    }
    while (*line && *line != L' ' && *line != L'\t') line++;
    return line;
}

int wmain(void) {
    enum { SIZE = 32768 };
    static wchar_t self[SIZE], program[SIZE], command[SIZE];

    DWORD length = GetModuleFileNameW(NULL, self, SIZE);
    if (length == 0 || length >= SIZE) fail("baul launcher: cannot find its own path\n");

    // self is <folder>\<name>.exe: name is what llvm.exe is asked to be.
    wchar_t *name = self;
    for (wchar_t *p = self; *p; p++)
        if (*p == L'\\' || *p == L'/') name = p + 1;
    wchar_t *dot = NULL;
    for (wchar_t *p = name; *p; p++)
        if (*p == L'.') dot = p;
    if (dot && lstrcmpiW(dot, L".exe") == 0) *dot = 0;

    const wchar_t *rest = arguments(GetCommandLineW());
    int folder = (int)(name - self);
    if (folder + lstrlenW(name) + lstrlenW(rest) + 16 >= SIZE) fail("baul launcher: command line too long\n");
    lstrcpynW(program, self, folder + 1);
    lstrcatW(program, L"llvm.exe");
    lstrcpyW(command, L"\"");
    lstrcatW(command, program);
    lstrcatW(command, L"\" ");
    lstrcatW(command, name);
    lstrcatW(command, rest);

    // llvm.exe runs in a job that ends with this process: a build tool that kills the launcher (a
    // timeout, a cancelled build) kills the compiler too. It starts inside the job, given as an
    // attribute of its creation; where Windows refuses that, it starts without one.
    HANDLE job = CreateJobObjectW(NULL, NULL);
    LPPROC_THREAD_ATTRIBUTE_LIST attributes = NULL;
    if (job) {
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = {0};
        limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof(limits));
        SIZE_T size = 0;
        InitializeProcThreadAttributeList(NULL, 1, 0, &size);
        attributes = HeapAlloc(GetProcessHeap(), 0, size);
        if (attributes && !(InitializeProcThreadAttributeList(attributes, 1, 0, &size) &&
                             UpdateProcThreadAttribute(attributes, 0, PROC_THREAD_ATTRIBUTE_JOB_LIST, &job,
                                                       sizeof(job), NULL, NULL)))
            attributes = NULL;
    }

    // Ctrl-C reaches llvm.exe through the console they share: the launcher only waits for it.
    SetConsoleCtrlHandler(NULL, TRUE);

    STARTUPINFOEXW startup = {0};
    PROCESS_INFORMATION process;
    BOOL started = FALSE;
    if (attributes) {
        startup.StartupInfo.cb = sizeof(startup);
        startup.lpAttributeList = attributes;
        started = CreateProcessW(program, command, NULL, NULL, TRUE, EXTENDED_STARTUPINFO_PRESENT, NULL, NULL,
                                 &startup.StartupInfo, &process);
    }
    if (!started) {
        STARTUPINFOW plain = {0};
        plain.cb = sizeof(plain);
        started = CreateProcessW(program, command, NULL, NULL, TRUE, 0, NULL, NULL, &plain, &process);
    }
    if (!started) fail("baul launcher: cannot start llvm.exe\n");
    CloseHandle(process.hThread);

    WaitForSingleObject(process.hProcess, INFINITE);
    DWORD code = 1;
    GetExitCodeProcess(process.hProcess, &code);
    return (int)code;
}
