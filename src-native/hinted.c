#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_OUTLINE_H
#include <stdlib.h>

/* Copy the hinted path before returning to Ada. No Ada exception crosses
   the C callbacks and no FreeType object outlives the font data. */
struct command { double kind, x, y, ax, ay, bx, by; };
struct path { struct command *items; unsigned count, capacity; };

static int append(void *ctx, int kind, const FT_Vector *to,
                  const FT_Vector *a, const FT_Vector *b)
{
    struct path *p = ctx;
    if (p->count == p->capacity) return 1;
    p->items[p->count++] = (struct command){
        kind, to->x / 64., to->y / 64.,
        a ? a->x / 64. : 0, a ? a->y / 64. : 0,
        b ? b->x / 64. : 0, b ? b->y / 64. : 0
    };
    return 0;
}

static int move(const FT_Vector *to, void *p) { return append(p, 0, to, NULL, NULL); }
static int line(const FT_Vector *to, void *p) { return append(p, 1, to, NULL, NULL); }
static int conic(const FT_Vector *a, const FT_Vector *to, void *p)
{ return append(p, 2, to, a, NULL); }
static int cubic(const FT_Vector *a, const FT_Vector *b, const FT_Vector *to, void *p)
{ return append(p, 3, to, a, b); }

unsigned textrender_hinted(const unsigned char *data, unsigned length, unsigned index,
                           unsigned glyph, unsigned size, struct command **result)
{
    FT_Library library;
    FT_Face face;
    FT_Outline_Funcs callbacks = {move, line, conic, cubic, 0, 0};
    struct path path = {0};
    *result = NULL;
    if (FT_Init_FreeType(&library)) return 0;
    if (!FT_New_Memory_Face(library, data, length, index, &face)) {
        if (!FT_Set_Pixel_Sizes(face, 0, size) &&
            !FT_Load_Glyph(face, glyph, FT_LOAD_NO_BITMAP | FT_LOAD_NO_AUTOHINT) &&
            face->glyph->format == FT_GLYPH_FORMAT_OUTLINE) {
            FT_Outline *outline = &face->glyph->outline;
            path.capacity = outline->n_points + 2u * outline->n_contours;
            path.items = calloc(path.capacity, sizeof *path.items);
            if (path.items && !FT_Outline_Decompose(outline, &callbacks, &path) && path.count)
                *result = path.items;
            else
                free(path.items);
        }
        FT_Done_Face(face);
    }
    FT_Done_FreeType(library);
    return *result ? path.count : 0;
}

void textrender_release(void *items) { free(items); }
