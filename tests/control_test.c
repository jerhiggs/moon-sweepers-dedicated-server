/* Isolated parser/auth-policy fixture. NOT a player or Steam validation. */
#include <assert.h>
#include "../native/server_network.c"
static unsigned auth_calls;
static int fake_begin(void *api,const void *ticket,int size,uint64_t id){(void)api;(void)ticket;(void)size;(void)id;auth_calls++;return 0;}
const char *MoonBuild_Hash(void){return "f76bd4f373cce1a0cbfd9776aec62c4cc3f81db83aa64f4f889023c014744e59";}
const char *MoonBuild_Version(void){return "1.0.7";}
int main(void){
 mode=MODE_SERVER;backend_ready=true;server_password_valid=true;server_password_length=8;memcpy(server_password,"testpass",8);sdk.begin_auth=fake_begin;
 AuthPayload a={0};a.bytes=1;a.password_length=8;memcpy(a.password,"testpass",8);memcpy(a.name,"fixture",7);memcpy(a.game_hash,MoonBuild_Hash(),64);
 ControlHeader h={CONTROL_MAGIC,CONTROL_VERSION,AUTH_REQUEST,offsetof(AuthPayload,ticket)+1};
 uint64_t id=(1ULL<<56)|(1ULL<<52)|(1ULL<<32)|123;
 a.game_hash[0]='0';consume_control(id,&h,(const uint8_t *)&a);assert(auth_calls==0);assert(!peer(id,false));
 memcpy(a.game_hash,MoonBuild_Hash(),64);a.password[0]='X';consume_control(id,&h,(const uint8_t *)&a);assert(auth_calls==0);
 a.password[0]='t';a.bytes=MAX_TICKET+1;consume_control(id,&h,(const uint8_t *)&a);assert(auth_calls==0);
 a.bytes=1;h.bytes--;consume_control(id,&h,(const uint8_t *)&a);assert(auth_calls==0);
 h.bytes++;allowlist_set=true;allow_count=0;consume_control(id,&h,(const uint8_t *)&a);assert(auth_calls==0);
 allowlist_set=false;consume_control(id,&h,(const uint8_t *)&a);assert(auth_calls==1);assert(peer(id,false)&&!peer(id,false)->authenticated);
 puts("PASS mismatch/password/length/allowlist rejection; BeginAuth alone never admits");return 0;
}
