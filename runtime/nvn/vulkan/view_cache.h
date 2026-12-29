#pragma once

// The render thread owns this pool. Group the (usually few) views of an image
// together so destroying a batch of textures never scans the whole cache per image.
// Slot zero terminates both bucket chains and the free list.
enum { VIEW_BITS = 14, VIEW_TAB = 1 << VIEW_BITS };
typedef struct { TexBackend *b; uint64_t k1, k2; VkImageView view; } ViewEnt;
static ViewEnt view_tab[VIEW_TAB + 1];
static uint16_t view_heads[VIEW_TAB], view_next[VIEW_TAB + 1];
static uint16_t view_free, view_used, view_victim;

static uint16_t *view_bucket(TexBackend *b) {
    uint64_t h = (uint64_t)(uintptr_t)b * 0x9E3779B97F4A7C15ull;
    return &view_heads[h >> (64 - VIEW_BITS)];
}

static VkImageView view_find(TexBackend *b, uint64_t k1, uint64_t k2) {
    for (uint16_t i = *view_bucket(b); i; i = view_next[i]) {
        ViewEnt *e = &view_tab[i];
        if (e->b == b && e->k1 == k1 && e->k2 == k2) return e->view;
    }
    return VK_NULL_HANDLE;
}

static void views_forget(TexBackend *b) {
    vk_view_gen++;
    uint16_t *link = view_bucket(b);
    while (*link) {
        uint16_t i = *link;
        if (view_tab[i].b != b) {
            link = &view_next[i];
            continue;
        }
        vk_defer_view(view_tab[i].view);
        *link = view_next[i];
        view_next[i] = view_free;
        view_free = i;
    }
}

static void view_insert(TexBackend *b, uint64_t k1, uint64_t k2, VkImageView v) {
    uint16_t i;
    if (view_free) {
        i = view_free;
        view_free = view_next[i];
    } else if (view_used < VIEW_TAB) {
        i = ++view_used;
    } else {
        // Pool full. Unlink a round-robin victim before reusing its slot.
        i = view_victim = view_victim % VIEW_TAB + 1;
        uint16_t *link = view_bucket(view_tab[i].b);
        while (*link != i) link = &view_next[*link];
        *link = view_next[i];
        vk_defer_view(view_tab[i].view);
        vk_view_gen++;
    }
    uint16_t *head = view_bucket(b);
    view_tab[i] = (ViewEnt){b, k1, k2, v};
    view_next[i] = *head;
    *head = i;
}
