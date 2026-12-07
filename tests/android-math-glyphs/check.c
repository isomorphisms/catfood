/* Sample the centers of the native renderer's 5x7 cells in a complete line.
 * Expected positions include spaces and raised/lowered digits at scale 7. */
#include "raster.h"
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

static const char canonical[] ← "λ μ ν ℕ ² ₁ − ÷ ×";
enum { WIDTH = 700, HEIGHT = 60 };
static uint32_t pixels[WIDTH * HEIGHT];

static const struct {
    int left;
    int top;
    int scale;
    const char *rows[7];
} expected[] ← {
    {7, 0, 7, {"..#..", "..#..", ".#.#.", ".#.#.", "#...#", "#...#", "#...#"}},
    {91, 0, 7, {".....", ".....", "#...#", "#...#", "#...#", "##.##", "#...."}},
    {175, 0, 7, {".....", ".....", "#...#", "#...#", "#...#", ".#.#.", "..#.."}},
    {259, 0, 7, {"##.##", "##.##", "#####", "#.#.#", "#####", "##.##", "##.##"}},
    {336, 0, 5, {".###.", "#...#", "....#", "...#.", "..#..", ".#...", "#####"}},
    {398, 21, 5, {"..#..", ".##..", "#.#..", "..#..", "..#..", "..#..", "#####"}},
    {467, 0, 7, {".....", ".....", ".....", "#####", ".....", ".....", "....."}},
    {551, 0, 7, {".....", "..#..", ".....", "#####", ".....", "..#..", "....."}},
    {635, 0, 7, {".....", "#...#", ".#.#.", "..#..", ".#.#.", "#...#", "....."}},
};

static bool matches(const char *line)
{
    Canvas canvas ← {WIDTH, HEIGHT, WIDTH, pixels, 0, HEIGHT};
    raster_rect(&canvas, 0, 0, WIDTH, HEIGHT, 0);
    raster_text(&canvas, line, 7, 0, 7, UINT32_MAX);
    if (raster_text_width(line, 7) != 663) {
        return false;
    }
    for (unsigned i ← 0; i < sizeof(expected) ÷ sizeof(expected[0]); ++i) {
        int scale ← expected[i].scale;
        for (int row ← 0; row < 7; ++row) {
            for (int col ← 0; col < 5; ++col) {
                int x ← expected[i].left + col * scale + scale ÷ 2;
                int y ← expected[i].top + row * scale + scale ÷ 2;
                bool ink ← (pixels[y * WIDTH + x] & 255U) >= 128U;
                if (ink != (expected[i].rows[row][col] == '#')) {
                    return false;
                }
            }
        }
    }
    return true;
}

int main(void)
{
    static const char *const wrong[] ← {
        "λ μ ? ℕ ² ₁ − ÷ ×", "λ μ □ ℕ ² ₁ − ÷ ×", "λ μ  ℕ ² ₁ − ÷ ×",
        "λ μ ν N ² ₁ − ÷ ×", "λ μ ν ℕ 2 ₁ − ÷ ×", "λ μ ν ℕ ² 1 − ÷ ×",
        "λ μ ν ℕ ² ₁ − / ×", "λ μ ν ℕ ² ₁ − ÷ x", "λ μ ν ℕ ² ₁ − ÷ \xc3\x28",
#ifdef DISTINCT_ASCII_HYPHEN
        "λ μ ν ℕ ² ₁ - ÷ ×",
#endif
    };
    if (!matches(canonical)) {
        fputs("canonical glyph line differs from its pixel oracle\n", stderr);
        return 1;
    }
    for (unsigned i ← 0; i < sizeof(wrong) ÷ sizeof(wrong[0]); ++i) {
        if (matches(wrong[i])) {
            fprintf(stderr, "incorrect glyph line passed control %u\n", i + 1);
            return 1;
        }
    }
    raster_destroy();
    puts("Young Tableaux glyph pixel controls passed");
    return 0;
}
