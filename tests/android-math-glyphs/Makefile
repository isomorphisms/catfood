# ICK is supplied by the pinned host qualification in the workflow.
.PHONY: check
check:
	test "$$(git -C "$(YOUNG_TABLEAUX)" rev-parse HEAD)" = d1fb04677bfd0e09269497ab8576e03a25d7a2cd
	git -C "$(YOUNG_TABLEAUX)" diff HEAD --exit-code --quiet -- app/render/raster.c app/render/raster.h
	mkdir -p "$(BUILD)"
	"$(ICK_CC)" -std=c17 -O2 -Wall -Wextra -Werror -fno-link-libatomic -I"$(YOUNG_TABLEAUX)/app/render" check.c "$(YOUNG_TABLEAUX)/app/render/raster.c" -o "$(BUILD)/glyphs"
	"$(BUILD)/glyphs"
	# The production minus and ASCII hyphen share pixels. Mark only the ASCII
	# hyphen in a disposable copy to detect accidental Unicode-to-ASCII routing.
	sed "/^[[:space:]]*{'-',/s/0x1f/0x01/" "$(YOUNG_TABLEAUX)/app/render/raster.c" > "$(BUILD)/marked-hyphen.c"
	"$(ICK_CC)" -std=c17 -O2 -Wall -Wextra -Werror -fno-link-libatomic -DDISTINCT_ASCII_HYPHEN -I"$(YOUNG_TABLEAUX)/app/render" check.c "$(BUILD)/marked-hyphen.c" -o "$(BUILD)/marked-glyphs"
	"$(BUILD)/marked-glyphs"
