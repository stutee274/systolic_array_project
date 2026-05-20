with open("gemm_A_matrix.hex") as f:
    lines_A = f.readlines()
with open("gemm_B_matrix.hex") as f:
    lines_B = f.readlines()

print(f"gemm_A_matrix.hex lines: {len(lines_A)}")  # MUST be 432
print(f"gemm_B_matrix.hex lines: {len(lines_B)}")  # MUST be 108

# ── Step 2: If wrong, regenerate correctly ────────────────────────
import numpy as np
np.random.seed(42)
C_in, C_out, H, W, K_h, K_w = 3, 4, 6, 6, 3, 3

input_img = np.random.randint(0,   127, (C_in, H, W),            dtype=np.int8)
weights   = np.random.randint(-15,  15, (C_out,C_in,K_h,K_w),   dtype=np.int8)

# im2col: shape must be (16, 27)
def im2col(inp, K_h, K_w, stride=1):
    C_in, H, W = inp.shape
    oh=(H-K_h)//stride+1; ow=(W-K_w)//stride+1
    cols = np.zeros((oh*ow, C_in*K_h*K_w), dtype=np.int8)
    for i,(y,x) in enumerate([(y,x)
            for y in range(oh) for x in range(ow)]):
        cols[i] = inp[:, y:y+K_h, x:x+K_w].flatten()
    return cols

A_matrix = im2col(input_img, K_h, K_w)      # (16, 27)
B_matrix = weights.reshape(C_out, -1)        # (4, 27)

assert A_matrix.shape == (16, 27), f"Wrong: {A_matrix.shape}"
assert B_matrix.shape == ( 4, 27), f"Wrong: {B_matrix.shape}"

# Export: FLAT, one value per line, 2-char hex, 2's complement
with open("gemm_A_matrix.hex", "w") as f:
    for v in A_matrix.flatten():             # 16*27 = 432 lines
        f.write(f"{int(v) & 0xFF:02X}\n")

with open("gemm_B_matrix.hex", "w") as f:
    for v in B_matrix.flatten():             # 4*27  = 108 lines
        f.write(f"{int(v) & 0xFF:02X}\n")

# Verify
print(f"A exported: {A_matrix.size} values")  # 432
print(f"B exported: {B_matrix.size} values")  # 108
print(f"A[0] first 5 values: {[hex(int(v)&0xFF) for v in A_matrix[0,:5]]}")
print(f"File line 1 should be: {int(A_matrix[0,0])&0xFF:02X}")
# Line 1 of your file shows 66 → A[0,0] must decode to 0x66 = 102 decimal
print(f"A[0,0] = {A_matrix[0,0]} → hex {int(A_matrix[0,0])&0xFF:02X}")