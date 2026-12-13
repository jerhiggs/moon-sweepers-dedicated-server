/* Unit seams exist ONLY in this test translation unit, never the release EXE. */
#ifndef UNICODE
#define UNICODE
#endif
#define _UNICODE
#define _WIN32_WINNT 0x0A00
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
static UINT drive_type=DRIVE_FIXED;
static DWORD child_exit=0;
static UINT WINAPI test_drive(LPCWSTR path) { (void)path;return drive_type; }
static BOOL WINAPI test_create(LPCWSTR app,LPWSTR cmd,LPSECURITY_ATTRIBUTES p,LPSECURITY_ATTRIBUTES t,BOOL inherit,DWORD flags,LPVOID env,LPCWSTR cwd,LPSTARTUPINFOW s,LPPROCESS_INFORMATION result) {
 (void)app;(void)cmd;(void)p;(void)t;(void)inherit;(void)flags;(void)env;(void)cwd;(void)s;
 result->hProcess=(HANDLE)2;result->hThread=(HANDLE)3;return TRUE;
}
static DWORD WINAPI test_wait(HANDLE h,DWORD ms){(void)h;(void)ms;return WAIT_OBJECT_0;}
static BOOL WINAPI test_exit(HANDLE h,LPDWORD code){(void)h;*code=child_exit;return TRUE;}
static BOOL WINAPI test_close(HANDLE h){(void)h;return TRUE;}
#define GetDriveTypeW test_drive
#define CreateProcessW test_create
#define WaitForSingleObject test_wait
#define GetExitCodeProcess test_exit
#define CloseHandle test_close
#define wWinMain included_bootstrap_main
#include "bootstrap.c"
#undef GetDriveTypeW
#undef CreateProcessW
#undef WaitForSingleObject
#undef GetExitCodeProcess
#undef CloseHandle
#undef wWinMain
int wmain(void) {
 WCHAR normalized[PATH_CAP]; Workspace work; DWORD code=0;int failures=0;
 ZeroMemory(&work,sizeof(work));StringCchCopyW(work.root,PATH_CAP,L"C:\\fixture");
 drive_type=DRIVE_FIXED;
 if(!normalize_root(L"C:\\fixture",normalized)){puts("FAIL local fixed path refused");failures++;}
 drive_type=DRIVE_REMOTE;
 if(normalize_root(L"Z:\\fixture",normalized)){puts("FAIL mapped network path accepted");failures++;}
 drive_type=DRIVE_UNKNOWN;
 if(normalize_root(L"Z:\\fixture",normalized)){puts("FAIL unknown drive accepted");failures++;}
 child_exit=0;
 if(!launch_gui(&work,&code)||code!=0){puts("FAIL successful child result lost");failures++;}
 child_exit=42;
 if(launch_gui(&work,&code)||code!=42){puts("FAIL nonzero child result not surfaced as native error");failures++;}
 if(!failures)puts("PASS bootstrap mapped/unknown drive refusal and nonzero child exit visibility policy");
 return failures?1:0;
}
