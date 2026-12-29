// clang -O2 -Wall -Wextra tools/test_view_cache.c -o test_view_cache
// Exercise the render-thread cache without requiring a Vulkan device.
#include <assert.h>
#include <stdint.h>
#include <stdio.h>

typedef struct { unsigned id; } TexBackend;
typedef uint32_t VkImageView;
#define VK_NULL_HANDLE 0
static uint32_t vk_view_gen;
static void vk_defer_view(VkImageView v);
#include "../runtime/nvn/vulkan/view_cache.h"

static TexBackend textures[VIEW_TAB + 1];
static unsigned deferred, created;
static unsigned char retired[4 * VIEW_TAB];
static void vk_defer_view(VkImageView v) {
    assert(v && v <= created && !retired[v]);
    retired[v] = 1;
    deferred++;
}

int main(void) {
    // Find two distinct owners that share a bucket on this machine.
    TexBackend *owners[VIEW_TAB] = {0}, *a = NULL, *b = NULL;
    for (unsigned i = 0; i <= VIEW_TAB; i++) {
        b = &textures[i];
        unsigned bucket = view_bucket(b) - view_heads;
        a = owners[bucket];
        if (a) break;
        owners[bucket] = b;
    }
    assert(a && b && a != b);
    for (unsigned i = 0; i < 32; i++) {
        view_insert(a, i, 1, ++created);
        view_insert(b, i, 1, ++created);
    }
    views_forget(a);
    assert(deferred == 32 && vk_view_gen == 1);
    for (unsigned i = 0; i < 32; i++) {
        assert(!view_find(a, i, 1));
        assert(view_find(b, i, 1) == 2 * i + 2);
        assert(!view_find(b, i, 2));
    }
    views_forget(b);
    assert(deferred == created);

    // Reuse all freed slots, wrap the eviction cursor, then release in bulk.
    for (unsigned pass = 0; pass < 3; pass++) {
        unsigned base = created;
        for (unsigned i = 0; i < VIEW_TAB; i++) {
            view_insert(&textures[i], pass, 0, ++created);
            assert(view_find(&textures[i], pass, 0) == created);
        }
        assert(created - deferred == VIEW_TAB);
        assert(vk_view_gen == 2 + pass * VIEW_TAB);
        if (pass == 0) {
            for (unsigned i = 0; i < VIEW_TAB; i++)
                assert(view_find(&textures[i], pass, 0) == base + i + 1);
        }
    }
    for (unsigned i = 0; i < VIEW_TAB; i++) views_forget(&textures[i]);
    assert(created == deferred);
    for (unsigned i = 0; i < VIEW_TAB; i++) assert(!view_heads[i]);
    printf("View cache passed (%u handles retired exactly once)\n", deferred);
}
