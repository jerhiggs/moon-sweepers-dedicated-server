#ifndef MOON_BUILD_IDENTITY_H
#define MOON_BUILD_IDENTITY_H
#include <stdbool.h>
#include <wchar.h>
bool MoonBuild_HashFile(const wchar_t *path,char hex[65]);
const char *MoonBuild_Lookup(const char *hash);
bool MoonBuild_Initialize(void);
const char *MoonBuild_Hash(void);
const char *MoonBuild_Version(void);
#endif
