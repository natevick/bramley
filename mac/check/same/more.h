static const char *const FACES[] = { "\xF0\x9F\x8E\xB5 Song", "Go \xF0\x9F\x8E\xA7\xF0\x9F\x94\xA5", "\xE2\x9D\xA4\xEF\xB8\x8F love", "a\xF0\x9F\x98\x80z" };
static const char *const SIGNS[] = { "star.fill", "music.note", "play.fill", "heart.circle", "\xF0\x9F\x8E\xB5", "\xF0\x9F\x94\xA5" };

static void an_icon(IconRun *o) {
    memset(o, 0, sizeof *o);
    uint32_t which = pick(6);
    size_t at = sizeof text;
    for (uint32_t i = 0; i < which; i++) at += strlen(SIGNS[i]);
    float side = step(12, 60);
    o->rect = (blood_f32x4){ step(0, W - 40), step(0, H - 40), side, side };
    o->clip = clip_box();
    o->byte_off = (uint32_t)at;
    o->byte_len = (uint32_t)strlen(SIGNS[which]);
    o->size_milli = (uint16_t)(side * 0.7f * 16);
    o->kind = which < 4 ? UI_ICON_SYMBOL : UI_ICON_EMOJI;
    for (int c = 0; c < 4; c++) o->rgba[c] = (uint8_t)pick(256);
    if (chance() < 0.6) o->rgba[3] = 255;
}

static void more_changes(uint32_t kind, uint32_t change, uint32_t q, uint32_t r) {
    if (change == 0) icon_count = kind == 11 ? 24 : 0;
    if (kind == 10) {
        for (uint32_t i = 0; i < r; i += 2) {
            const char *face = FACES[i / 2 % 4];
            memset(text + runs[i].byte_off, 0, 24);
            memcpy(text + runs[i].byte_off, face, strlen(face));
            runs[i].byte_len = (uint32_t)strlen(face);
        }
    }
    if (kind == 11) {
        size_t at = sizeof text;
        for (uint32_t i = 0; i < 6; at += strlen(SIGNS[i++])) memcpy(signs + at, SIGNS[i], strlen(SIGNS[i]));
        for (uint32_t i = 0; i < icon_count; i++) if (change == 0 || i % 5 == change) an_icon(&icons[i]);
    }
    if (kind == 12) {
        for (uint32_t i = q - 3; i < q; i++) {
            if (change > 0 && i != q - 1 - change % 3) continue;
            a_quad(&quads[i], 0);
            quads[i].rect = (blood_f32x4){ step(0, W / 2), step(0, H / 2), step(40, 240), step(40, 160) };
            quads[i].fill = (blood_f16x4){ (_Float16)0.1f, (_Float16)0.1f, (_Float16)0.12f, (_Float16)0.2f };
            quads[i].border[3] = (_Float16)some(0.4f, 1);
            quads[i].flags = (quads[i].flags & ~0xFFFEu) | 4u | 16u;
        }
    }
}
