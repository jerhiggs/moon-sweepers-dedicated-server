/* New detours are installed only after opt-in, exact binary identity, dynamic
   managed ABI validation and the independently mapped native entry checks.
   Reader is forwarded opaquely: class-reference ABI, never a guessed layout. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <string.h>
#include <stdint.h>
#include "MinHook.h"
#include "belt_diag.h"
#include "build_identity.h"
typedef const void BM;
static struct {
 void *(__cdecl *klass)(const void *,const char *,const char *);
 const BM *(__cdecl *method)(void *,const char *,int);
 uint32_t (__cdecl *count)(const BM *);
 uint32_t (__cdecl *flags)(const BM *,uint32_t *);
 const void *(__cdecl *param)(const BM *,uint32_t);
 const void *(__cdecl *ret)(const BM *);
 int (__cdecl *type)(const void *);
 bool (__cdecl *byref)(const void *);
 bool (__cdecl *generic)(const BM *);
 char *(__cdecl *name)(const void *);
 void (__cdecl *free)(void *);
 void *(__cdecl *type_class)(const void *);
 int32_t (__cdecl *value_size)(void *,uint32_t *);
} bh;
static void (__cdecl *bh_step)(void *,float,const BM *);
static void (__cdecl *bh_apply)(void *,void *,float,const BM *);
static void __cdecl bh_step_hook(void *self,float dt,const BM *info){uint64_t begin=MoonBelt_Begin();bh_step(self,dt,info);MoonBelt_Step(begin,dt);}
static void __cdecl bh_apply_hook(void *self,void *reader,float age,const BM *info){uint64_t begin=MoonBelt_Begin();bh_apply(self,reader,age,info);MoonBelt_Apply(begin,age);}
static bool bh_type(const void *t,const char *expected){
 if(!t||bh.byref(t))return false;
 /* R is precisely a managed class reference (not a struct/ref/out). Its
    identity is irrelevant to this void* forwarding hook; never dereferenced. */
 if(strcmp(expected,"R")==0)return bh.type(t)==0x12;
 char *name=bh.name(t);bool ok=name&&strcmp(name,expected)==0;
 if(name)bh.free(name);
 return ok;
}
static bool bh_id(const void *t){
 if(bh_type(t,"System.UInt64"))return true;
 if(!bh_type(t,"Steamworks.CSteamID")||bh.type(t)!=0x11)return false;
 uint32_t align=0;void *k=bh.type_class(t);return k&&bh.value_size(k,&align)==8;
}
static bool bh_signature(const BM *m,const char *ret,unsigned count,const char **params){
 if(!m||bh.count(m)!=count||bh.generic(m))return false;
 uint32_t impl=0;if(bh.flags(m,&impl)&0x10)return false;
 if(!bh_type(bh.ret(m),ret))return false;
 for(unsigned i=0;i<count;i++)if(strcmp(params[i],"ID")==0?!bh_id(bh.param(m,i)):!bh_type(bh.param(m,i),params[i]))return false;
 return true;
}
static void *bh_code(const BM *m,HMODULE module,uintptr_t rva){
 if(!m)return NULL;
 void *p=*(void *const *)m;MEMORY_BASIC_INFORMATION v;
 if(!p||(rva&&(uintptr_t)p!=(uintptr_t)module+rva)||VirtualQuery(p,&v,sizeof(v))!=sizeof(v)||v.State!=MEM_COMMIT||(v.Protect&PAGE_GUARD)||!(v.Protect&(PAGE_EXECUTE|PAGE_EXECUTE_READ|PAGE_EXECUTE_READWRITE|PAGE_EXECUTE_WRITECOPY)))return NULL;
 return p;
}
void MoonBelt_Install(HMODULE module,const void *image,bool server,void (*report)(const char *)){
 if(!MoonBelt_OptIn())return;
 if(strcmp(MoonBuild_Hash(),"f76bd4f373cce1a0cbfd9776aec62c4cc3f81db83aa64f4f889023c014744e59")!=0){report("belt diagnostics disabled: exact 1.0.7 build gate");return;}
#define BAPI(field,export) do{FARPROC p=GetProcAddress(module,"il2cpp_" export);memcpy(&bh.field,&p,sizeof(p));if(!p){report("belt diagnostics disabled: metadata API unavailable");return;}}while(0)
 BAPI(klass,"class_from_name");BAPI(method,"class_get_method_from_name");BAPI(count,"method_get_param_count");BAPI(flags,"method_get_flags");BAPI(param,"method_get_param");BAPI(ret,"method_get_return_type");BAPI(type,"type_get_type");BAPI(byref,"type_is_byref");BAPI(generic,"method_is_generic");BAPI(name,"type_get_name");BAPI(free,"free");BAPI(type_class,"class_from_type");BAPI(value_size,"class_value_size");
#undef BAPI
 void *world=bh.klass(image,"MoonCleaners","MoonWorld"),*crew=bh.klass(image,"MoonCleaners","MoonCrewSession");
 if(!world||!crew){report("belt diagnostics disabled: classes unavailable");return;}
 const BM *step=bh.method(world,"StepConveyors",1),*apply=bh.method(world,"ApplyCrewBelts",2),*send=bh.method(crew,"SendBytes",5),*recv=bh.method(crew,"ReceiveWorld",2);
 const char *sp[]={"System.Single"},*ap[]={"R","System.Single"},*tx[]={"ID","System.Byte[]","System.Int32","System.Int32","System.Boolean"},*rx[]={"ID","System.Byte[]"};
 if(!bh_signature(step,"System.Void",1,sp)||!bh_signature(apply,"System.Void",2,ap)||!bh_signature(send,"System.Boolean",5,tx)||!bh_signature(recv,"System.Void",2,rx)){report("belt diagnostics disabled: managed signature mismatch");return;}
 void *s=bh_code(step,module,0x7ffdb0),*a=bh_code(apply,module,0x730850);
 if(!s||!a||!bh_code(send,module,0x86bfb0)||!bh_code(recv,module,0)){report("belt diagnostics disabled: executable entry mismatch");return;}
 bool created_s=false,created_a=false;
 if(MH_CreateHook(s,bh_step_hook,(void **)&bh_step)==MH_OK){created_s=true;if(MH_CreateHook(a,bh_apply_hook,(void **)&bh_apply)==MH_OK)created_a=true;}
 if(created_s&&created_a&&MoonBelt_Start(server?"server":"client")&&MH_EnableHook(s)==MH_OK&&MH_EnableHook(a)==MH_OK){report("belt diagnostics armed: exact build and runtime ABI verified; 180 seconds from first belt packet; correction count unmeasured");return;}
 MoonBelt_Stop();
 if(created_s){MH_DisableHook(s);MH_RemoveHook(s);}if(created_a){MH_DisableHook(a);MH_RemoveHook(a);}
 report("belt diagnostics disabled: optional hook/writer initialization failed; game hooks unchanged");
}
