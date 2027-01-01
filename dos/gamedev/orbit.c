/* Orbit: collect the gold stars. Allegro 4, VGA mode 13h. */
#include <allegro.h>
#include <stdio.h>
#include <stdlib.h>

static PALETTE colors = {
    { 3,  4, 13, 0}, { 9,  8, 23, 0}, {19, 10, 31, 0}, {37, 13, 34, 0},
    {52, 20, 32, 0}, {63, 32, 26, 0}, {63, 53, 26, 0}, {63, 63, 58, 0},
    {12, 51, 59, 0}, { 6, 23, 43, 0}, {32, 33, 50, 0}
};

static void landscape(BITMAP *sky)
{
    int i, x, y;
    clear_bitmap(sky);
    for (i = 1; i <= 4; ++i)
        rectfill(sky, 0, 48 + i * 22, 319, 199, i);
    for (i = 0; i < 125; ++i)
        putpixel(sky, rand() % 320, rand() % 140, i % 3 ? 10 : 7);
    circlefill(sky, 240, 144, 36, 6);
    for (y = 132; y < 170; y += 7)
        rectfill(sky, 202, y, 278, y + (y - 130) / 10, 5);
    for (i = 2; i >= 0; --i) {
        y = 170 - i * 12;
        for (x = -40; x < 340; x += 40)
            triangle(sky, x - 40, 199, x + 24, y - rand() % 28,
                     x + 88, 199, i);
    }
    rectfill(sky, 0, 182, 319, 199, 0);
    textout_centre_ex(sky, font, "ARROWS  Move     ESC  Quit", 160, 187, 8, -1);
}

int main(void)
{
    BITMAP *sky, *frame;
    int x = 62, y = 80, tx = 202, ty = 56, score = 0, tick = 0;
    if (allegro_init() != 0 || install_keyboard() != 0 ||
        set_gfx_mode(GFX_VGA, 320, 200, 0, 0) != 0) {
        fprintf(stderr, "Allegro setup failed: %s\n", allegro_error);
        return 1;
    }
    set_palette(colors);
    sky = create_bitmap(320, 200);
    frame = create_bitmap(320, 200);
    if (!sky || !frame) {
        allegro_exit();
        return 1;
    }
    landscape(sky);
    for (;;) {
        int r = 5 + ((tick++ >> 3) & 1);
        int code = keypressed() ? readkey() >> 8 : 0;
        if (key[KEY_ESC] || code == KEY_ESC) break;
        if ((key[KEY_LEFT]  || code == KEY_LEFT)  && x > 14)  x -= 2;
        if ((key[KEY_RIGHT] || code == KEY_RIGHT) && x < 308) x += 2;
        if ((key[KEY_UP]    || code == KEY_UP)    && y > 24)  y -= 2;
        if ((key[KEY_DOWN]  || code == KEY_DOWN)  && y < 172) y += 2;
        if (abs(x - tx) < 12 && abs(y - ty) < 10) {
            ++score;
            tx = 18 + rand() % 284;
            ty = 28 + rand() % 136;
        }
        blit(sky, frame, 0, 0, 0, 0, 320, 200);
        circlefill(frame, tx, ty, 3, 6);
        hline(frame, tx - r, ty, tx + r, 6);
        vline(frame, tx, ty - r, ty + r, 6);
        putpixel(frame, tx, ty, 7);
        triangle(frame, x - 7, y - 2, x - 7, y + 2, x - 7 - r, y, 5);
        triangle(frame, x - 8, y - 6, x + 10, y, x - 8, y + 6, 8);
        triangle(frame, x - 6, y, x + 10, y, x - 8, y + 6, 9);
        rectfill(frame, x - 3, y - 2, x + 1, y, 7);
        textout_ex(frame, font, "ORBIT", 8, 7, 8, -1);
        textprintf_right_ex(frame, font, 311, 7, 6, -1, "STARS %03d", score);
        vsync();
        blit(frame, screen, 0, 0, 0, 0, 320, 200);
    }
    destroy_bitmap(frame);
    destroy_bitmap(sky);
    allegro_exit();
    printf("Stars collected: %d\n", score);
    return 0;
}
END_OF_MAIN()
