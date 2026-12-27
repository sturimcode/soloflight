#pragma once
#include <stdint.h>
// Part of macOS, declared here because Swift can't see <sandbox.h>.
int sandbox_init(const char *profile, uint64_t flags, char **error);
