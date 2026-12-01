.PHONY: all test check clean

GNAT = gnatmake
OBJ_DIR = obj
BIN_DIR = bin
PROJECT_FILE = garbage_collection.gpr

all: $(BIN_DIR)/main $(BIN_DIR)/tests

$(BIN_DIR)/main: src/main.adb
	mkdir -p $(OBJ_DIR) $(BIN_DIR)
	gprbuild -P $(PROJECT_FILE)

$(BIN_DIR)/tests: src/tests.adb
	mkdir -p $(OBJ_DIR) $(BIN_DIR)
	gprbuild -P $(PROJECT_FILE)

test: $(BIN_DIR)/tests
	@echo "Running V&V test suite..."
	@$(BIN_DIR)/tests

# Randomised comparison of the collectors with an independent graph model (seed 8086)
check:
	mkdir -p $(OBJ_DIR) $(BIN_DIR)
	$(GNAT) -gnat2022 -gnata -Isrc -D $(OBJ_DIR) -o $(BIN_DIR)/check_gc_tracing check_gc_tracing.adb
	$(BIN_DIR)/check_gc_tracing
	$(GNAT) -gnat2022 -gnata -Isrc -D $(OBJ_DIR) -o $(BIN_DIR)/check_gc_refcount check_gc_refcount.adb
	$(BIN_DIR)/check_gc_refcount

clean:
	rm -rf $(OBJ_DIR)/* $(BIN_DIR)/*
