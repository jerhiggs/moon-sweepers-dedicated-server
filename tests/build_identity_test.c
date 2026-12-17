#include <assert.h>
#include <windows.h>
#include <stdio.h>
#include <string.h>
#include "build_identity.h"
/* Build identity's explicit role gate; production uses server_network.c. */
static bool dedicated_role,client_role;
bool MoonNet_IsDedicated(void){return dedicated_role;}
bool MoonNet_IsClient(void){return client_role;}
int main(void) {
 char hash[65];
 FILE *f=fopen("hash-fixture.bin","wb");assert(f);fputs("abc",f);fclose(f);
 if(!MoonBuild_HashFile(L"hash-fixture.bin",hash)){printf("hash failed Win32 error=%lu\n",GetLastError());return 1;}
 assert(strcmp(hash,"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")==0);
 assert(!MoonBuild_HashFile(L"missing-fixture.bin",hash));
 assert(MoonBuild_Lookup("unknown")==NULL);
 assert(MoonBuild_Lookup("f76bd4f373cce1a0cbfd9776aec62c4cc3f81db83aa64f4f889023c014744e59"));
 assert(strcmp(MoonBuild_Lookup("f76bd4f373cce1a0cbfd9776aec62c4cc3f81db83aa64f4f889023c014744e59"),"1.0.7")==0);
 assert(strcmp(MoonBuild_Lookup("106b28aa7deef1054639a5f48c2c3ae9623a309e0e49631d8b5dfa29a6d5b88f"),"1.0.6")==0);
 assert(strcmp(MoonBuild_Lookup("14f711a6a3b1b7cd803a03f85cc6c6201c5b546ab9b90329533f5cb8ae2e7f13"),"1.0.5")==0);
 const char *experimental="900ec63617214d282f0c6d932d75953f6b0a06b4390816268a896054ca6077c7";
 SetEnvironmentVariableA("MOON_EXPERIMENTAL_BUILD",NULL);
 SetEnvironmentVariableA("MOON_DEDICATED",NULL);
 SetEnvironmentVariableA("MOON_CONNECT",NULL);
 assert(!MoonBuild_Lookup(experimental));
 client_role=true;assert(strcmp(MoonBuild_Lookup(experimental),"1.1")==0);
 client_role=false;dedicated_role=true;assert(!MoonBuild_Lookup(experimental));
 SetEnvironmentVariableA("MOON_DEDICATED","1");
 SetEnvironmentVariableA("MOON_EXPERIMENTAL_BUILD","27085255");assert(!MoonBuild_Lookup(experimental));
 SetEnvironmentVariableA("MOON_EXPERIMENTAL_BUILD","27483193");assert(strcmp(MoonBuild_Lookup(experimental),"1.1")==0);
 SetEnvironmentVariableA("MOON_CONNECT","not-empty");assert(!MoonBuild_Lookup(experimental));
 assert(!MoonBuild_Lookup("unknown"));
 puts("PASS SHA256 file hashing, missing-file rejection, exact build lookup");return 0;
}
