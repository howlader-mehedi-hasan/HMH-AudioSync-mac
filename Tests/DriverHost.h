#pragma once
#include "../Sources/Render.h"
#ifdef __cplusplus
extern "C" {
#endif
void LoadDriverFixture(const char *path);
float FixtureVolume(void);
bool FixtureMuted(void);
void SetFixtureVolume(float value);
void SetFixtureMuted(bool value);
uint32_t FixtureChanges(void);
#ifdef __cplusplus
}
#endif
