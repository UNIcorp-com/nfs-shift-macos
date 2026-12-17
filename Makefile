BUILD_DIR := build
DYLIB     := $(BUILD_DIR)/libmetal_shader_fix.dylib
SRC       := src/libmetal_shader_fix.m

.PHONY: all build install install-both uninstall verify clean

all: build

build: $(DYLIB)

$(DYLIB): $(SRC)
	@mkdir -p $(BUILD_DIR)
	clang -arch x86_64 -arch arm64 -dynamiclib -O2 -fobjc-arc \
		-framework Foundation -framework AppKit -framework Metal -framework QuartzCore \
		-install_name @rpath/libmetal_shader_fix.dylib \
		$(SRC) -o $(DYLIB)
	lipo -info $(DYLIB)

install:
	bash install.sh

install-both:
	bash install.sh --both

uninstall:
	bash uninstall.sh

verify:
	@for app in "/Applications/Need for Speed SHIFT.app" "$(HOME)/Applications/Need for Speed SHIFT.app"; do \
		if [ -d "$$app" ]; then \
			echo "Verifying $$app"; \
			codesign --verify --deep --strict --verbose=2 "$$app"; \
		fi; \
	done

clean:
	rm -rf $(BUILD_DIR)
