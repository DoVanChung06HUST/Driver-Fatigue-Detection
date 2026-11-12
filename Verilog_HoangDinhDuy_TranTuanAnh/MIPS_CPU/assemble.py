r"""Assembler MIPS 32-bit cho tap lenh cua SoC Driver Fatigue Detection.
Bien dich firmware.asm thanh firmware.hex nap vao imem.v.
"""

from __future__ import annotations
import re
import sys
from pathlib import Path

REGISTERS = {
    "$zero": 0, "$0": 0,
    "$at": 1,   "$1": 1,
    "$v0": 2,   "$v1": 3,
    "$a0": 4,   "$a1": 5,  "$a2": 6,  "$a3": 7,
    "$t0": 8,   "$t1": 9,  "$t2": 10, "$t3": 11, "$t4": 12, "$t5": 13, "$t6": 14, "$t7": 15,
    "$s0": 16,  "$s1": 17, "$s2": 18, "$s3": 19, "$s4": 20, "$s5": 21, "$s6": 22, "$s7": 23,
    "$t8": 24,  "$t9": 25,
    "$k0": 26,  "$k1": 27,
    "$gp": 28,  "$sp": 29, "$fp": 30, "$ra": 31,
}

OPCODES = {
    "addi": 0x08,
    "andi": 0x0C,
    "ori":  0x0D,
    "lui":  0x0F,
    "lw":   0x23,
    "sw":   0x2B,
    "beq":  0x04,
    "bne":  0x05,
    "j":    0x02,
}

FUNCT_R = {
    "add": 0x20,
    "sub": 0x22,
    "and": 0x24,
    "or":  0x25,
    "slt": 0x2A,
}


def parse_val(token: str) -> int:
    token = token.strip()
    if token.startswith("0x") or token.startswith("0X"):
        return int(token, 16)
    return int(token, 10)


def assemble(source_code: str) -> list[int]:
    # Pass 1: Parse lines and record labels
    lines = source_code.splitlines()
    instructions = []
    labels = {}
    current_pc = 0

    clean_lines = []
    for line in lines:
        line = re.sub(r"#.*", "", line).strip()
        if not line:
            continue
        # Check for label
        if ":" in line:
            parts = line.split(":", 1)
            label = parts[0].strip()
            labels[label] = current_pc
            rest = parts[1].strip()
            if rest:
                clean_lines.append((rest, current_pc))
                current_pc += 4
        else:
            clean_lines.append((line, current_pc))
            current_pc += 4

    # Pass 2: Generate machine code
    machine_codes = []
    for line, pc in clean_lines:
        tokens = [t.strip().rstrip(",") for t in re.split(r"[\s,]+", line) if t.strip()]
        inst = tokens[0].lower()

        if inst == "nop":
            machine_codes.append(0x00000000)
        elif inst in FUNCT_R:
            # rd, rs, rt
            rd = REGISTERS[tokens[1]]
            rs = REGISTERS[tokens[2]]
            rt = REGISTERS[tokens[3]]
            funct = FUNCT_R[inst]
            code = (0x00 << 26) | (rs << 21) | (rt << 16) | (rd << 11) | funct
            machine_codes.append(code)
        elif inst == "lui":
            # lui rt, imm
            rt = REGISTERS[tokens[1]]
            imm = parse_val(tokens[2]) & 0xFFFF
            code = (OPCODES["lui"] << 26) | (rt << 16) | imm
            machine_codes.append(code)
        elif inst in ("addi", "andi", "ori"):
            # inst rt, rs, imm
            rt = REGISTERS[tokens[1]]
            rs = REGISTERS[tokens[2]]
            imm = parse_val(tokens[3]) & 0xFFFF
            code = (OPCODES[inst] << 26) | (rs << 21) | (rt << 16) | imm
            machine_codes.append(code)
        elif inst in ("lw", "sw"):
            # lw rt, offset(rs)
            rt = REGISTERS[tokens[1]]
            match = re.match(r"(-?\d+|0x[0-9a-fA-F]+)\((.*?)\)", tokens[2])
            if not match:
                raise ValueError(f"Khong parse duoc memory operand: {tokens[2]}")
            offset = parse_val(match.group(1)) & 0xFFFF
            rs = REGISTERS[match.group(2).strip()]
            code = (OPCODES[inst] << 26) | (rs << 21) | (rt << 16) | offset
            machine_codes.append(code)
        elif inst in ("beq", "bne"):
            # beq rs, rt, label
            rs = REGISTERS[tokens[1]]
            rt = REGISTERS[tokens[2]]
            target = tokens[3]
            if target in labels:
                target_pc = labels[target]
                offset = (target_pc - (pc + 4)) // 4
            else:
                offset = parse_val(target)
            offset &= 0xFFFF
            code = (OPCODES[inst] << 26) | (rs << 21) | (rt << 16) | offset
            machine_codes.append(code)
        elif inst == "j":
            target = tokens[1]
            if target in labels:
                target_pc = labels[target]
                target_idx = (target_pc >> 2) & 0x03FFFFFF
            else:
                target_idx = parse_val(target) & 0x03FFFFFF
            code = (OPCODES["j"] << 26) | target_idx
            machine_codes.append(code)
        else:
            raise ValueError(f"Lenh khong ho tro: {line}")

    return machine_codes


def main():
    base_dir = Path(__file__).resolve().parent
    asm_path = base_dir / "firmware.asm"
    hex_path = base_dir / "firmware.hex"

    if not asm_path.is_file():
        print(f"Khong tim thay {asm_path}")
        return

    code_str = asm_path.read_text(encoding="utf-8")
    words = assemble(code_str)

    hex_lines = [f"{w:08x}" for w in words]
    hex_path.write_text("\n".join(hex_lines) + "\n", encoding="utf-8")
    print(f"Bien dich thanh cong {len(words)} lenh vao {hex_path.name}:")
    for i, (w, h) in enumerate(zip(words, hex_lines)):
        print(f"  [{i*4:04x}] {h}")


if __name__ == "__main__":
    main()
