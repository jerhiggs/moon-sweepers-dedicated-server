/* Managed-signature fixture only, not a game runtime test. */
#include <assert.h>
#include "../native/moon_host.c"
static uint32_t flags,count=1;
static const char *param="System.Boolean",*returns="System.Threading.Tasks.Task";
static uint32_t get_flags(const Method *m,uint32_t *impl){(void)m;*impl=0;return flags;}
static uint32_t get_count(const Method *m){(void)m;return count;}
static const void *get_param(const Method *m,uint32_t i){(void)m;(void)i;return param;}
static const void *get_return(const Method *m){(void)m;return returns;}
static char *get_name(const void *type){return _strdup(type);}
int main(void){
 api.method_get_flags=get_flags;api.method_get_param_count=get_count;api.method_get_param=get_param;api.method_get_return_type=get_return;api.type_get_name=get_name;api.free=free;
 const Method *m=(const Method *)1;
 assert(save_signature(m));flags=0x10;assert(!save_signature(m));flags=0;
 param="System.Int32";assert(!save_signature(m));param="System.Boolean";
 returns="System.Void";assert(!save_signature(m));returns="System.Threading.Tasks.Task";
 count=2;assert(!save_signature(m));assert(!save_signature(NULL));
 puts("PASS save invocation rejects wrong static/parameter/return/arity contracts");return 0;
}
