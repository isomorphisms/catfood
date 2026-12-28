include windows/Makefile
.PHONY: components
components:
	node windows/components.mjs build $(CCWIN)

.PHONY: idric
idric:
	node windows/compiler.mjs build $(CCWIN)
