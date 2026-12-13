#!/usr/bin/env python3
"""Make eco/ram_init.hex: 256 random bytes (fixed seed), used to preload
the RAM in the activity runs. A real SRAM powers up with random contents;
with all-x RAM the read mux would show no toggles at all, which hides the
cost of the RAM read path. The test programs never read RAM before
writing it, so the preload does not change any program result."""
import random
random.seed(8)
with open("eco/ram_init.hex", "w") as f:
    for _ in range(256):
        f.write(f"{random.randrange(256):02x}\n")
