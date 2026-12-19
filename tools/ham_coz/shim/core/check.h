#pragma once
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#define furi_assert(x) assert(x)
#define furi_check(x) do { if(!(x)) { fprintf(stderr, "furi_check %s:%d\n", __FILE__, __LINE__); abort(); } } while(0)
#define furi_crash(...) abort()
