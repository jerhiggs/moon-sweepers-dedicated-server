#ifndef MOON_BELT_DIAG_H
#define MOON_BELT_DIAG_H
#include <windows.h>
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
typedef struct {bool valid;uint64_t mono,utc;size_t bytes;int incoming,reliable;char hash[65];} MoonBeltPacket;
bool MoonBelt_OptIn(void);
bool MoonBelt_Enabled(void);
bool MoonBelt_Start(const char *role);
void MoonBelt_Stop(void);
uint64_t MoonBelt_Begin(void);
MoonBeltPacket MoonBelt_PacketBegin(const void *data,size_t bytes,int channel,int incoming,int reliable);
void MoonBelt_PacketEnd(MoonBeltPacket *packet,int result);
void MoonBelt_Step(uint64_t begin,float dt);
void MoonBelt_Apply(uint64_t begin,float age);
void MoonBelt_Install(HMODULE module,const void *image,bool server,void (*report)(const char *));
#endif
