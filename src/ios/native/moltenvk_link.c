// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

// The renderer looks this function up by name, so nothing else refers to the static MoltenVK
// library and the linker would leave it out.
extern void vkGetInstanceProcAddr(void);

__attribute__((used)) void (*const moltenvk_entry_point)(void) = &vkGetInstanceProcAddr;
