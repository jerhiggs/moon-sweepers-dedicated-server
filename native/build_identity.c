#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wincrypt.h>
#include <stdio.h>
#include <string.h>
#include "build_identity.h"
static char current_hash[65];
static const char *current_version;
bool MoonBuild_HashFile(const wchar_t *path,char hex[65]) {
 HCRYPTPROV provider=0;HCRYPTHASH hash=0;HANDLE file=INVALID_HANDLE_VALUE;
 bool ok=false;unsigned char buffer[65536],digest[32];DWORD count=0,size=32;
 hex[0]=0;
 if(!CryptAcquireContextW(&provider,NULL,NULL,PROV_RSA_AES,CRYPT_VERIFYCONTEXT))goto done;
 if(!CryptCreateHash(provider,CALG_SHA_256,0,0,&hash))goto done;
 file=CreateFileW(path,GENERIC_READ,FILE_SHARE_READ,NULL,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,NULL);
 if(file==INVALID_HANDLE_VALUE)goto done;
 for(;;){if(!ReadFile(file,buffer,sizeof(buffer),&count,NULL))goto done;if(!count)break;if(!CryptHashData(hash,buffer,count,0))goto done;}
 if(!CryptGetHashParam(hash,HP_HASHVAL,digest,&size,0)||size!=32)goto done;
 for(unsigned i=0;i<32;i++)snprintf(hex+2*i,3,"%02x",digest[i]);
 ok=true;
done:
 if(file!=INVALID_HANDLE_VALUE)CloseHandle(file);
 if(hash)CryptDestroyHash(hash);
 if(provider)CryptReleaseContext(provider,0);
 return ok;
}
const char *MoonBuild_Lookup(const char *hash) {
 static const struct {const char *hash,*version;} builds[]={
  {"14f711a6a3b1b7cd803a03f85cc6c6201c5b546ab9b90329533f5cb8ae2e7f13","1.0.5"},
  {"106b28aa7deef1054639a5f48c2c3ae9623a309e0e49631d8b5dfa29a6d5b88f","1.0.6"},
  {"f76bd4f373cce1a0cbfd9776aec62c4cc3f81db83aa64f4f889023c014744e59","1.0.7"}
 };
 if(!hash)return NULL;
 for(unsigned i=0;i<sizeof(builds)/sizeof(builds[0]);i++)if(strcmp(hash,builds[i].hash)==0)return builds[i].version;
 return NULL;
}
bool MoonBuild_Initialize(void) {
 wchar_t path[32768];DWORD count=GetModuleFileNameW(NULL,path,32768);
 if(!count||count>=32768)return false;
 wchar_t *leaf=wcsrchr(path,L'\\');if(!leaf||leaf-path>32740)return false;
 wcscpy(leaf+1,L"GameAssembly.dll");
 if(!MoonBuild_HashFile(path,current_hash))return false;
 current_version=MoonBuild_Lookup(current_hash);return current_version!=NULL;
}
const char *MoonBuild_Hash(void){return current_hash;}
const char *MoonBuild_Version(void){return current_version?current_version:"unknown";}
