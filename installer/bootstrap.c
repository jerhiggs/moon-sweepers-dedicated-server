/* Fixed-payload, asInvoker Win64 bootstrap. No download, elevation or script override.
 * SHA256 checks detect corruption, NOT authenticity: this candidate is unsigned.
 * Windows runtime/ACL acceptance must be tested on Windows, not inferred from cross-compilation.
 */
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#define _WIN32_WINNT 0x0A00
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <bcrypt.h>
#include <aclapi.h>
#include <sddl.h>
#include <shellapi.h>
#include <strsafe.h>
#include <wchar.h>
#include <string.h>

#define PATH_CAP 512
#define MAX_ROOT_CHARS 220 /* WinPS 5.1 still has legacy path limits. */
#define MAX_PARENTS 128
#define COUNT_OF(a) (sizeof(a) / sizeof((a)[0]))

typedef struct {
    WORD id;
    const WCHAR *name;
    DWORD size;
    BYTE sha256[32];
} Payload;
#include "payload_table.h"

/* These paths and the generated payload table are compile-time constants only. */
static const WCHAR *const directories[] = {
    L"", L"scripts", L"installer", L"native", L"native\\out", L"LICENSES"
};
typedef struct {
    WCHAR root[PATH_CAP];
    HANDLE parents[MAX_PARENTS];
    size_t parent_count;
    HANDLE dirs[COUNT_OF(directories)];
    BOOL dir_created[COUNT_OF(directories)];
    HANDLE files[PAYLOAD_COUNT];
    BOOL file_created[PAYLOAD_COUNT];
    BY_HANDLE_FILE_INFORMATION identities[PAYLOAD_COUNT];
    const BYTE *resources[PAYLOAD_COUNT];
    BCRYPT_ALG_HANDLE algorithm;
    PSECURITY_DESCRIPTOR descriptor;
    SECURITY_ATTRIBUTES security;
} Workspace;

static BOOL valid_handle(HANDLE handle) {
    return handle != NULL && handle != INVALID_HANDLE_VALUE;
}

static void show_error(const WCHAR *message) {
    MessageBoxW(NULL, message, L"Moon Sweepers Client Setup", MB_OK | MB_ICONERROR);
}

static BOOL path_join(WCHAR *out, const WCHAR *root, const WCHAR *relative) {
    if (!relative[0]) return SUCCEEDED(StringCchCopyW(out, PATH_CAP, root));
    return SUCCEEDED(StringCchPrintfW(out, PATH_CAP, L"%ls\\%ls", root, relative));
}

static BOOL hash_bytes(Workspace *work, const BYTE *data, DWORD size, const BYTE *expected) {
    BCRYPT_HASH_HANDLE hash = NULL;
    BYTE digest[32];
    BOOL ok = FALSE;
    if (BCryptCreateHash(work->algorithm, &hash, NULL, 0, NULL, 0, 0) < 0) return FALSE;
    if (BCryptHashData(hash, (PUCHAR)data, size, 0) >= 0 &&
        BCryptFinishHash(hash, digest, sizeof(digest), 0) >= 0)
        ok = memcmp(digest, expected, sizeof(digest)) == 0;
    BCryptDestroyHash(hash);
    return ok;
}

static BOOL verify_resources(Workspace *work, HINSTANCE instance) {
    size_t i;
    if (BCryptOpenAlgorithmProvider(&work->algorithm, BCRYPT_SHA256_ALGORITHM, NULL, 0) < 0)
        return FALSE;
    for (i = 0; i < PAYLOAD_COUNT; ++i) {
        HRSRC resource = FindResourceW(instance, MAKEINTRESOURCEW(payloads[i].id), RT_RCDATA);
        HGLOBAL loaded;
        if (!resource || SizeofResource(instance, resource) != payloads[i].size) return FALSE;
        loaded = LoadResource(instance, resource);
        if (!loaded) return FALSE;
        work->resources[i] = (const BYTE *)LockResource(loaded);
        if (!work->resources[i] ||
            !hash_bytes(work, work->resources[i], payloads[i].size, payloads[i].sha256)) return FALSE;
    }
    return TRUE; /* ALL resources are verified before even creating a directory. */
}

static BOOL make_security(Workspace *work) {
    HANDLE token = NULL;
    DWORD needed = 0;
    TOKEN_USER *user = NULL;
    LPWSTR sid = NULL;
    WCHAR sddl[512];
    BOOL ok = FALSE;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return FALSE;
    GetTokenInformation(token, TokenUser, NULL, 0, &needed);
    if (!needed) goto done;
    user = (TOKEN_USER *)HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, needed);
    if (!user || !GetTokenInformation(token, TokenUser, user, needed, &needed)) goto done;
    if (!ConvertSidToStringSidW(user->User.Sid, &sid)) goto done;
    /* Protected DACL: current user and SYSTEM only, inheritable by our children. */
    if (FAILED(StringCchPrintfW(sddl, COUNT_OF(sddl),
        L"O:%lsD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;%ls)", sid, sid))) goto done;
    if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(sddl, SDDL_REVISION_1,
                                                               &work->descriptor, NULL)) goto done;
    work->security.nLength = sizeof(work->security);
    work->security.lpSecurityDescriptor = work->descriptor;
    work->security.bInheritHandle = FALSE;
    ok = TRUE;
done:
    if (sid) LocalFree(sid);
    if (user) HeapFree(GetProcessHeap(), 0, user);
    if (token) CloseHandle(token);
    return ok;
}

static BOOL private_directory(HANDLE handle, PSECURITY_DESCRIPTOR expected) {
    PSECURITY_DESCRIPTOR actual = NULL;
    PSID owner = NULL, expected_owner = NULL;
    PACL acl = NULL, expected_acl = NULL;
    SECURITY_DESCRIPTOR_CONTROL control;
    DWORD revision;
    BOOL present, defaulted, ok = FALSE;
    WORD i;
    if (!GetSecurityDescriptorOwner(expected, &expected_owner, &defaulted) ||
        !GetSecurityDescriptorDacl(expected, &present, &expected_acl, &defaulted) ||
        !present || !expected_acl) return FALSE;
    if (GetSecurityInfo(handle, SE_FILE_OBJECT, OWNER_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION,
                        &owner, NULL, &acl, NULL, &actual) != ERROR_SUCCESS) return FALSE;
    if (!owner || !acl || !EqualSid(owner, expected_owner) ||
        !GetSecurityDescriptorControl(actual, &control, &revision) ||
        !(control & SE_DACL_PROTECTED) || acl->AceCount != expected_acl->AceCount) goto done;
    for (i = 0; i < acl->AceCount; ++i) {
        ACE_HEADER *ace, *expected_ace;
        if (!GetAce(acl, i, (LPVOID *)&ace) || !GetAce(expected_acl, i, (LPVOID *)&expected_ace) ||
            ace->AceSize != expected_ace->AceSize || memcmp(ace, expected_ace, ace->AceSize) != 0)
            goto done;
    }
    ok = TRUE;
done:
    LocalFree(actual);
    return ok;
}

static HANDLE lock_directory(const WCHAR *path, PSECURITY_DESCRIPTOR expected) {
    BY_HANDLE_FILE_INFORMATION info;
    HANDLE handle = CreateFileW(path, FILE_READ_ATTRIBUTES | (expected ? DELETE | READ_CONTROL : 0),
        FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING,
        FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (!valid_handle(handle)) return INVALID_HANDLE_VALUE;
    if (!GetFileInformationByHandle(handle, &info) ||
        !(info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) ||
        (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) ||
        (expected && !private_directory(handle, expected))) {
        CloseHandle(handle);
        return INVALID_HANDLE_VALUE;
    }
    return handle; /* Deny deletion/renaming while any owned descendants are in use. */
}

static BOOL normalize_root(const WCHAR *input, WCHAR *out) {
    DWORD length = GetFullPathNameW(input, PATH_CAP, out, NULL);
    size_t i, start;
    if (!length || length >= PATH_CAP || length > MAX_ROOT_CHARS) return FALSE;
    /* Local, drive-absolute paths only: no network, device namespace or ADS. */
    if (!((out[0] >= L'A' && out[0] <= L'Z') || (out[0] >= L'a' && out[0] <= L'z')) ||
        out[1] != L':' || out[2] != L'\\') return FALSE;
    WCHAR volume[4] = {out[0], L':', L'\\', 0};
    if (GetDriveTypeW(volume) != DRIVE_FIXED) return FALSE;
    if (length > 3 && out[length - 1] == L'\\') out[--length] = L'\0';
    if (length <= 3) return FALSE;
    start = 3;
    for (i = 3; i <= length; ++i) {
        WCHAR c = out[i];
        if (c == L'\0' || c == L'\\') {
            if (i == start || out[i - 1] == L'.' || out[i - 1] == L' ') return FALSE;
            start = i + 1;
        } else if (c < 32 || wcschr(L"\"<>|?*:/", c)) return FALSE;
    }
    return TRUE;
}

static BOOL lock_parents(Workspace *work) {
    WCHAR path[PATH_CAP];
    size_t i, length = wcslen(work->root);
    if (FAILED(StringCchCopyW(path, PATH_CAP, work->root))) return FALSE;
    for (i = 2; i < length; ++i) {
        WCHAR saved;
        HANDLE handle;
        if (path[i] != L'\\') continue;
        /* Keep C:\ intact for the volume root. */
        saved = path[i == 2 ? 3 : i];
        path[i == 2 ? 3 : i] = L'\0';
        handle = lock_directory(path, NULL);
        path[i == 2 ? 3 : i] = saved;
        if (!valid_handle(handle)) return FALSE;
        if (work->parent_count == MAX_PARENTS) {
            CloseHandle(handle);
            return FALSE;
        }
        work->parents[work->parent_count++] = handle;
    }
    return TRUE;
}

static BOOL create_workspace(Workspace *work, const WCHAR *requested) {
    WCHAR input[PATH_CAP];
    if (!make_security(work)) return FALSE;
    if (requested) {
        if (!normalize_root(requested, work->root) || !lock_parents(work)) return FALSE;
        /* Existing files/directories are NEVER adopted, modified or cleaned up. */
        if (!CreateDirectoryW(work->root, &work->security)) return FALSE;
    } else {
        BYTE random[16];
        WCHAR hex[33], temp[PATH_CAP];
        DWORD length = GetTempPathW(PATH_CAP, temp);
        size_t i;
        unsigned attempt;
        BOOL created = FALSE;
        if (!length || length >= PATH_CAP) return FALSE;
        for (attempt = 0; attempt < 16; ++attempt) {
            if (BCryptGenRandom(NULL, random, sizeof(random), BCRYPT_USE_SYSTEM_PREFERRED_RNG) < 0)
                return FALSE;
            for (i = 0; i < sizeof(random); ++i) {
                static const WCHAR digits[] = L"0123456789abcdef";
                hex[i * 2] = digits[random[i] >> 4];
                hex[i * 2 + 1] = digits[random[i] & 15];
            }
            hex[32] = L'\0';
            if (FAILED(StringCchPrintfW(input, PATH_CAP, L"%lsMoonSweepers-Client-%ls", temp, hex)) ||
                !normalize_root(input, work->root)) return FALSE;
            if (!attempt && !lock_parents(work)) return FALSE;
            if (CreateDirectoryW(work->root, &work->security)) { created = TRUE; break; }
            if (GetLastError() != ERROR_ALREADY_EXISTS && GetLastError() != ERROR_FILE_EXISTS)
                return FALSE;
        }
        if (!created) return FALSE;
    }
    work->dir_created[0] = TRUE;
    work->dirs[0] = lock_directory(work->root, work->descriptor);
    if (!valid_handle(work->dirs[0])) return FALSE;
    /* A drive letter alone is not locality: mapped SMB paths have no reparse bit.
     * A volume GUID resolved from the locked root establishes a local backing volume. */
    WCHAR resolved[PATH_CAP];
    const WCHAR *prefix = L"\\\\?\\Volume{";
    DWORD length = GetFinalPathNameByHandleW(work->dirs[0], resolved, PATH_CAP, VOLUME_NAME_GUID);
    return length && length < PATH_CAP && wcsncmp(resolved, prefix, wcslen(prefix)) == 0;
}

static BOOL same_file(const BY_HANDLE_FILE_INFORMATION *a, const BY_HANDLE_FILE_INFORMATION *b) {
    return a->dwVolumeSerialNumber == b->dwVolumeSerialNumber &&
           a->nFileIndexHigh == b->nFileIndexHigh && a->nFileIndexLow == b->nFileIndexLow;
}

static BOOL verify_file(Workspace *work, HANDLE file, size_t index) {
    BYTE buffer[16384], digest[32];
    DWORD received;
    LARGE_INTEGER size, zero;
    BCRYPT_HASH_HANDLE hash = NULL;
    BY_HANDLE_FILE_INFORMATION info;
    BOOL ok = FALSE;
    zero.QuadPart = 0;
    if (!GetFileInformationByHandle(file, &info) ||
        (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) ||
        info.nNumberOfLinks != 1 || !same_file(&info, &work->identities[index]) ||
        !GetFileSizeEx(file, &size) || size.QuadPart != payloads[index].size ||
        !SetFilePointerEx(file, zero, NULL, FILE_BEGIN)) return FALSE;
    if (BCryptCreateHash(work->algorithm, &hash, NULL, 0, NULL, 0, 0) < 0) return FALSE;
    for (;;) {
        if (!ReadFile(file, buffer, sizeof(buffer), &received, NULL)) goto done;
        if (!received) break;
        if (BCryptHashData(hash, buffer, received, 0) < 0) goto done;
    }
    if (BCryptFinishHash(hash, digest, sizeof(digest), 0) >= 0)
        ok = memcmp(digest, payloads[index].sha256, sizeof(digest)) == 0;
done:
    BCryptDestroyHash(hash);
    return ok;
}

static BOOL extract_payload(Workspace *work) {
    WCHAR path[PATH_CAP];
    size_t i;
    for (i = 1; i < COUNT_OF(directories); ++i) {
        if (!path_join(path, work->root, directories[i]) ||
            !CreateDirectoryW(path, &work->security)) return FALSE;
        work->dir_created[i] = TRUE;
        work->dirs[i] = lock_directory(path, work->descriptor);
        if (!valid_handle(work->dirs[i])) return FALSE;
    }
    for (i = 0; i < PAYLOAD_COUNT; ++i) {
        HANDLE file;
        DWORD written;
        BOOL ok;
        if (!path_join(path, work->root, payloads[i].name)) return FALSE;
        file = CreateFileW(path, GENERIC_WRITE, 0, &work->security, CREATE_NEW,
                           FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
        if (!valid_handle(file)) return FALSE;
        work->file_created[i] = TRUE;
        ok = GetFileInformationByHandle(file, &work->identities[i]) &&
             WriteFile(file, work->resources[i], payloads[i].size, &written, NULL) &&
             written == payloads[i].size && FlushFileBuffers(file);
        CloseHandle(file);
        if (!ok) return FALSE;
        /* Reopen read-only: no write or delete sharing, retained until child exit.
         * Verify the reopened identity AND bytes; never trust a path alone. */
        work->files[i] = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING,
                                    FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_SEQUENTIAL_SCAN, NULL);
        if (!valid_handle(work->files[i]) || !verify_file(work, work->files[i], i)) return FALSE;
    }
    return TRUE;
}

static BOOL launch_gui(Workspace *work, DWORD *exit_code) {
    WCHAR system[PATH_CAP], powershell[PATH_CAP], script[PATH_CAP], command[2048];
    STARTUPINFOW startup;
    PROCESS_INFORMATION process;
    UINT length = GetSystemDirectoryW(system, PATH_CAP);
    BOOL ok;
    if (!length || length >= PATH_CAP ||
        !path_join(powershell, system, L"WindowsPowerShell\\v1.0\\powershell.exe") ||
        !path_join(script, work->root, L"installer\\client-setup.ps1")) return FALSE;
    /* Both quoted values are validated file paths with no quotes or trailing slash.
     * No command interpreter, PATH lookup, forwarded args or user-provided script. */
    if (FAILED(StringCchPrintfW(command, COUNT_OF(command),
        L"\"%ls\" -NoLogo -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File \"%ls\"",
        powershell, script))) return FALSE;
    ZeroMemory(&startup, sizeof(startup));
    ZeroMemory(&process, sizeof(process));
    startup.cb = sizeof(startup);
    if (!CreateProcessW(powershell, command, NULL, NULL, FALSE, CREATE_NO_WINDOW,
                        NULL, work->root, &startup, &process)) {
        *exit_code = GetLastError();
        return FALSE;
    }
    CloseHandle(process.hThread);
    ok = WaitForSingleObject(process.hProcess, INFINITE) == WAIT_OBJECT_0 &&
         GetExitCodeProcess(process.hProcess, exit_code) && *exit_code == 0;
    CloseHandle(process.hProcess);
    return ok;
}

static BOOL dispose_handle(HANDLE handle) {
    FILE_DISPOSITION_INFO disposition;
    disposition.DeleteFile = TRUE;
    return SetFileInformationByHandle(handle, FileDispositionInfo, &disposition, sizeof(disposition));
}

static BOOL release_workspace(Workspace *work, BOOL remove_owned) {
    size_t i;
    BOOL ok = TRUE;
    WCHAR path[PATH_CAP];
    for (i = 0; i < PAYLOAD_COUNT; ++i) {
        if (valid_handle(work->files[i])) CloseHandle(work->files[i]);
        if (remove_owned && work->file_created[i]) {
            HANDLE file;
            BY_HANDLE_FILE_INFORMATION info;
            if (!path_join(path, work->root, payloads[i].name)) { ok = FALSE; continue; }
            file = CreateFileW(path, DELETE | FILE_READ_ATTRIBUTES, 0, NULL, OPEN_EXISTING,
                               FILE_FLAG_OPEN_REPARSE_POINT, NULL);
            if (!valid_handle(file)) { ok = FALSE; continue; }
            /* Never remove a substituted name, reparse point or someone else's file. */
            if (!GetFileInformationByHandle(file, &info) ||
                (info.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DIRECTORY)) ||
                info.nNumberOfLinks != 1 || !same_file(&info, &work->identities[i]) ||
                !dispose_handle(file)) ok = FALSE;
            CloseHandle(file);
        }
    }
    for (i = COUNT_OF(directories); i > 0; --i) {
        HANDLE directory = work->dirs[i - 1];
        if (valid_handle(directory)) {
            if (remove_owned && !dispose_handle(directory)) ok = FALSE;
            CloseHandle(directory);
        } else if (remove_owned && work->dir_created[i - 1]) ok = FALSE;
    }
    for (i = work->parent_count; i > 0; --i) CloseHandle(work->parents[i - 1]);
    if (work->descriptor) LocalFree(work->descriptor);
    if (work->algorithm) BCryptCloseAlgorithmProvider(work->algorithm, 0);
    return ok;
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE previous, PWSTR command_line, int show) {
    int argc = 0;
    LPWSTR *argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    Workspace work;
    BOOL verify_only = FALSE, keep = FALSE, success = FALSE;
    const WCHAR *extract_to = NULL, *error = NULL;
    WCHAR child_error[512];
    DWORD exit_code = 1;
    HANDLE instance_mutex = NULL;
    BOOL owns_mutex = FALSE;
    (void)previous; (void)command_line; (void)show;
    ZeroMemory(&work, sizeof(work));
    if (!argv) {
        show_error(L"Cannot read setup arguments.");
        return 1;
    }
    if (argc == 2 && wcscmp(argv[1], L"--verify-only") == 0) verify_only = TRUE;
    else if (argc == 3 && wcscmp(argv[1], L"--extract-to") == 0 && argv[2][0]) extract_to = argv[2];
    else if (argc != 1) {
        error = L"Invalid arguments. Use no arguments, --verify-only, or --extract-to <NEW local directory>.";
        goto done;
    }
    if (!verify_resources(&work, instance)) {
        error = L"Setup payload verification failed. Nothing was extracted or executed. Obtain a fresh setup file from the trusted source.";
        goto done;
    }
    if (!create_workspace(&work, extract_to)) {
        error = L"Cannot create a protected setup directory. The extraction target must be NEW, on a local drive, without links or junctions. Keep its path under 220 characters. Existing targets are never reused.";
        goto done;
    }
    if (!extract_payload(&work)) {
        error = L"Setup extraction or SHA256 verification failed. No setup script was executed.";
        goto done;
    }
    if (!verify_only && !extract_to) {
        instance_mutex = CreateMutexW(&work.security, TRUE, L"Local\\MoonSweepersClientSetup");
        if (!instance_mutex || GetLastError() == ERROR_ALREADY_EXISTS) {
            error = L"Moon Sweepers setup is already open in this Windows session. Close the other setup window before retrying. No game files were changed by this instance.";
            goto done;
        }
        owns_mutex = TRUE;
    }
    if (verify_only || extract_to) {
        exit_code = 0;
        keep = extract_to != NULL;
    } else if (!launch_gui(&work, &exit_code)) {
        StringCchPrintfW(child_error, COUNT_OF(child_error), L"The Windows setup interface could not start or exited with an error (Windows status 0x%08lX). Built-in Windows PowerShell 5.1 and Windows Forms are required. Security policy may block execution; do not disable protection. No successful installation is implied.", exit_code);
        error = child_error;
        goto done;
    }
    success = TRUE;
done:
    if (owns_mutex) ReleaseMutex(instance_mutex);
    if (instance_mutex) CloseHandle(instance_mutex);
    if (!release_workspace(&work, success && keep ? FALSE : TRUE)) {
        show_error(L"Some owned setup files could not be removed safely. No unrelated files were removed. Close programs using the extraction directory and remove the remaining setup files manually.");
        if (!exit_code) exit_code = 1;
    }
    if (error) show_error(error);
    LocalFree(argv);
    return (int)exit_code;
}