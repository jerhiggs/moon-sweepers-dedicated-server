/* Opt-in observational telemetry. No payloads, identities, save/auth data or
   game-object layouts are persisted. Hot hooks never perform file I/O or wait
   for the writer: contention drops telemetry, not gameplay. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wincrypt.h>
#include <stdio.h>
#include <string.h>
#include <wchar.h>
#include <math.h>
#include "belt_diag.h"
#define BD_WINDOW_US 180000000ULL
#define BD_FILE_CAP 4194304U
#define BD_PACKET_RATE 128U
#define BD_STEP_RATE 120U
#define BD_BUFFER 65536U
#define BD_MAX_PACKET 65536U
static SRWLOCK bd_lock=SRWLOCK_INIT;
static volatile LONG bd_enabled,bd_dropped;
static volatile LONG64 bd_started;
static unsigned bd_written,bd_pending,bd_used[3];
static uint64_t bd_epoch,bd_last_step;
static char bd_buffer[BD_BUFFER],bd_flush[BD_BUFFER];
static HANDLE bd_file=INVALID_HANDLE_VALUE;
static HCRYPTPROV bd_crypto;
static LARGE_INTEGER bd_frequency;
static wchar_t bd_marker[32768],bd_output[32768];
#ifdef MOON_BELT_TEST
static uint64_t bd_test_now;
#endif
static uint64_t bd_now(void){
#ifdef MOON_BELT_TEST
 return bd_test_now;
#else
 LARGE_INTEGER q;QueryPerformanceCounter(&q);
 return ((uint64_t)q.QuadPart/(uint64_t)bd_frequency.QuadPart)*1000000ULL+
        ((uint64_t)q.QuadPart%(uint64_t)bd_frequency.QuadPart)*1000000ULL/(uint64_t)bd_frequency.QuadPart;
#endif
}
static uint64_t bd_utc(void){FILETIME f;ULARGE_INTEGER n;GetSystemTimeAsFileTime(&f);n.LowPart=f.dwLowDateTime;n.HighPart=f.dwHighDateTime;return (n.QuadPart-116444736000000000ULL)/10;}
/* Called with lock held. Every accepted byte is reserved against the whole-file
   cap, including in-flight writer bytes. Never append a partial JSON record. */
static bool bd_append(const char *s){
 size_t n=strlen(s);
 if(bd_enabled&&(n+256>BD_FILE_CAP-bd_written||n+256>BD_BUFFER-bd_pending)){
  const char *why=n+256>BD_FILE_CAP-bd_written?"file_cap":"buffer_cap";
  InterlockedExchange(&bd_enabled,0);InterlockedIncrement(&bd_dropped);
  char end[192];snprintf(end,sizeof(end),"{\"event\":\"end\",\"reason\":\"%s\",\"dropped\":%ld}\n",why,(long)InterlockedCompareExchange(&bd_dropped,0,0));
  bd_append(end);return false;
 }
 if(n>BD_FILE_CAP-bd_written||n>BD_BUFFER-bd_pending){InterlockedExchange(&bd_enabled,0);InterlockedIncrement(&bd_dropped);return false;}
 memcpy(bd_buffer+bd_pending,s,n);bd_pending+=(unsigned)n;bd_written+=(unsigned)n;return true;
}
static void bd_end(const char *why){
 if(!InterlockedExchange(&bd_enabled,0))return;
 char s[192];snprintf(s,sizeof(s),"{\"event\":\"end\",\"reason\":\"%s\",\"mono_us\":%llu,\"dropped\":%ld}\n",why,(unsigned long long)bd_now(),(long)InterlockedCompareExchange(&bd_dropped,0,0));bd_append(s);
}
static bool bd_window(uint64_t now){
 if(!bd_enabled)return false;
 if(bd_started&&now-(uint64_t)bd_started>=BD_WINDOW_US){bd_end("window");return false;}
 return true;
}
static bool bd_budget(unsigned kind,uint64_t now){
 uint64_t epoch=now/1000000;
 if(epoch!=bd_epoch){bd_epoch=epoch;memset(bd_used,0,sizeof(bd_used));}
 unsigned cap=kind==1?BD_STEP_RATE:BD_PACKET_RATE;
 if(bd_used[kind]>=cap){InterlockedIncrement(&bd_dropped);return false;}
 bd_used[kind]++;return true;
}
/* Writer only; no call from a game/transport hook. */
static void bd_pump(void){
 AcquireSRWLockExclusive(&bd_lock);bd_window(bd_now());
 unsigned n=bd_pending;memcpy(bd_flush,bd_buffer,n);bd_pending=0;
 bool finish=!bd_enabled;
 ReleaseSRWLockExclusive(&bd_lock);
 if(n&&bd_file!=INVALID_HANDLE_VALUE){DWORD written=0;if(!WriteFile(bd_file,bd_flush,n,&written,NULL)||written!=n)InterlockedExchange(&bd_enabled,0);}
 if(finish&&bd_file!=INVALID_HANDLE_VALUE){CloseHandle(bd_file);bd_file=INVALID_HANDLE_VALUE;}
}
static void bd_close(void){
 InterlockedExchange(&bd_enabled,0);bd_pump();
 if(bd_crypto){CryptReleaseContext(bd_crypto,0);bd_crypto=0;}
}
static bool bd_open(const wchar_t *path,const char *role){
 bd_written=bd_pending=0;bd_started=0;bd_epoch=0;bd_last_step=0;bd_dropped=0;memset(bd_used,0,sizeof(bd_used));
 if(!QueryPerformanceFrequency(&bd_frequency)||bd_frequency.QuadPart<=0)return false;
 if(!CryptAcquireContextW(&bd_crypto,NULL,NULL,PROV_RSA_AES,CRYPT_VERIFYCONTEXT))return false;
 bd_file=CreateFileW(path,GENERIC_WRITE,FILE_SHARE_READ,NULL,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,NULL);
 if(bd_file==INVALID_HANDLE_VALUE){CryptReleaseContext(bd_crypto,0);bd_crypto=0;return false;}
 InterlockedExchange(&bd_enabled,1);
 char s[384];snprintf(s,sizeof(s),"{\"event\":\"armed\",\"schema\":1,\"role\":\"%s\",\"window_s\":180,\"cap_bytes\":4194304,\"packet_max_bytes\":65536,\"packet_rate\":128,\"step_rate\":120,\"mono_us\":%llu,\"utc_us\":%llu}\n",role,(unsigned long long)bd_now(),(unsigned long long)bd_utc());bd_append(s);return true;
}
bool MoonBelt_Enabled(void){return InterlockedCompareExchange(&bd_enabled,0,0)!=0;}
bool MoonBelt_OptIn(void){
 wchar_t path[32768];DWORD n=GetModuleFileNameW(NULL,path,32768);
 if(!n||n>=32768)return false;
 wchar_t *slash=wcsrchr(path,L'\\');if(!slash||slash-path>32690)return false;
 slash[1]=0;wcscpy(bd_marker,path);wcscat(bd_marker,L"moon-belt-diagnostic.enable");
 wcscpy(bd_output,path);wcscat(bd_output,L"moon-belt-diagnostic.jsonl");
 DWORD a=GetFileAttributesW(bd_marker);
 if(a==INVALID_FILE_ATTRIBUTES||(a&(FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_REPARSE_POINT)))return false;
 a=GetFileAttributesW(bd_output);return a==INVALID_FILE_ATTRIBUTES||!(a&(FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_REPARSE_POINT));
}
static DWORD WINAPI bd_worker(void *unused){
 (void)unused;unsigned count=0;
 while(InterlockedCompareExchange(&bd_enabled,0,0)){
  Sleep(250);
  if(++count%4==0&&GetFileAttributesW(bd_marker)==INVALID_FILE_ATTRIBUTES){AcquireSRWLockExclusive(&bd_lock);bd_end("marker_removed");ReleaseSRWLockExclusive(&bd_lock);}
  bd_pump();
 }
 bd_close();return 0;
}
bool MoonBelt_Start(const char *role){
 if(!MoonBelt_OptIn()||!bd_open(bd_output,role))return false;
 HANDLE thread=CreateThread(NULL,0,bd_worker,NULL,0,NULL);
 if(!thread){bd_close();return false;}CloseHandle(thread);return true;
}
void MoonBelt_Stop(void){
 if(TryAcquireSRWLockExclusive(&bd_lock)){bd_end("shutdown");ReleaseSRWLockExclusive(&bd_lock);}
 else InterlockedExchange(&bd_enabled,0);
}
uint64_t MoonBelt_Begin(void){
 if(!InterlockedCompareExchange(&bd_enabled,0,0))return 0;
 uint64_t started=(uint64_t)InterlockedCompareExchange64(&bd_started,0,0);
 if(!started)return 0;
 uint64_t now=bd_now();return now-started<BD_WINDOW_US?now:0;
}
MoonBeltPacket MoonBelt_PacketBegin(const void *data,size_t bytes,int channel,int incoming,int reliable){
 MoonBeltPacket p={0};
 if(!InterlockedCompareExchange(&bd_enabled,0,0)||channel!=1||!data||bytes<2||bytes>BD_MAX_PACKET)return p;
 const unsigned char *b=data;if(b[0]!=0x30||b[1]!=0x27)return p;
 if(!TryAcquireSRWLockExclusive(&bd_lock)){InterlockedIncrement(&bd_dropped);return p;}
 uint64_t now=bd_now(),utc=bd_utc();
 if(!bd_window(now)||!bd_budget(0,now)){ReleaseSRWLockExclusive(&bd_lock);return p;}
 if(!bd_started){InterlockedExchange64(&bd_started,(LONG64)now);char s[160];snprintf(s,sizeof(s),"{\"event\":\"start\",\"mono_us\":%llu,\"utc_us\":%llu}\n",(unsigned long long)now,(unsigned long long)bd_utc());bd_append(s);}
 HCRYPTHASH h=0;unsigned char digest[32];DWORD size=32;
 bool ok=CryptCreateHash(bd_crypto,CALG_SHA_256,0,0,&h)&&CryptHashData(h,b,(DWORD)bytes,0)&&CryptGetHashParam(h,HP_HASHVAL,digest,&size,0)&&size==32;
 if(h)CryptDestroyHash(h);
 if(ok&&bd_enabled){p.valid=true;p.mono=now;p.utc=utc;p.bytes=bytes;p.incoming=incoming;p.reliable=reliable;for(unsigned i=0;i<32;i++)snprintf(p.hash+2*i,3,"%02x",digest[i]);}
 else bd_end("hash_failure");
 ReleaseSRWLockExclusive(&bd_lock);return p;
}
void MoonBelt_PacketEnd(MoonBeltPacket *p,int result){
 if(!p->valid)return;
 p->valid=false;
 if(!TryAcquireSRWLockExclusive(&bd_lock)){InterlockedIncrement(&bd_dropped);return;}
 if(bd_window(bd_now())){char s[512];snprintf(s,sizeof(s),"{\"event\":\"%s\",\"mono_us\":%llu,\"utc_us\":%llu,\"bytes\":%llu,\"sha256\":\"%s\",\"reliable\":%d,\"result\":%d,\"duration_us\":%llu}\n",p->incoming?"recv":"send",(unsigned long long)p->mono,(unsigned long long)p->utc,(unsigned long long)p->bytes,p->hash,p->reliable,result,(unsigned long long)(bd_now()-p->mono));bd_append(s);}
 ReleaseSRWLockExclusive(&bd_lock);
}
void MoonBelt_Step(uint64_t begin,float dt){
 if(!begin)return;
 uint64_t end=bd_now();if(!TryAcquireSRWLockExclusive(&bd_lock)){InterlockedIncrement(&bd_dropped);return;}
 uint64_t gap=bd_last_step?begin-bd_last_step:0;bd_last_step=begin;
 if(bd_window(end)&&bd_budget(1,begin)){char s[320],value[40];if(isfinite(dt))snprintf(value,sizeof(value),"%.9g",(double)dt);else strcpy(value,"null");snprintf(s,sizeof(s),"{\"event\":\"step\",\"mono_us\":%llu,\"utc_us\":%llu,\"dt\":%s,\"gap_us\":%llu,\"duration_us\":%llu}\n",(unsigned long long)begin,(unsigned long long)bd_utc(),value,(unsigned long long)gap,(unsigned long long)(end-begin));bd_append(s);}
 ReleaseSRWLockExclusive(&bd_lock);
}
void MoonBelt_Apply(uint64_t begin,float age){
 if(!begin)return;
 uint64_t end=bd_now();if(!TryAcquireSRWLockExclusive(&bd_lock)){InterlockedIncrement(&bd_dropped);return;}
 if(bd_window(end)&&bd_budget(2,begin)){char s[256],value[40];if(isfinite(age))snprintf(value,sizeof(value),"%.9g",(double)age);else strcpy(value,"null");snprintf(s,sizeof(s),"{\"event\":\"apply\",\"mono_us\":%llu,\"utc_us\":%llu,\"age\":%s,\"duration_us\":%llu}\n",(unsigned long long)begin,(unsigned long long)bd_utc(),value,(unsigned long long)(end-begin));bd_append(s);}
 ReleaseSRWLockExclusive(&bd_lock);
}
