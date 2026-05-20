import numpy as np

# ── CONFIG ──────────────────────────────────────────────
ACC_BITS = 32
ACC_MAX  =  (1 << (ACC_BITS-1)) - 1
ACC_MIN  = -(1 << (ACC_BITS-1))
np.random.seed(42)
C_in, C_out = 3, 4
H,  W       = 6, 6
K_h, K_w    = 3, 3

# ── DATA GENERATION ─────────────────────────────────────
input_img = np.random.randint(0,   127, (C_in,H,W),              dtype=np.int8)
weights   = np.random.randint(-15,  15, (C_out,C_in,K_h,K_w),   dtype=np.int8)
biases    = np.random.randint(-5,    5, (C_out,),                 dtype=np.int32)

# ── IM2COL ───────────────────────────────────────────────
def im2col(inp, K_h, K_w, stride=1):
    C_in,H,W = inp.shape
    oh=(H-K_h)//stride+1; ow=(W-K_w)//stride+1
    cols=np.zeros((oh*ow, C_in*K_h*K_w),dtype=np.int32)
    for i,(y,x) in enumerate([(y,x)
            for y in range(oh) for x in range(ow)]):
        cols[i]=inp[:,y:y+K_h,x:x+K_w].flatten()
    return cols

# ── CONV AS GEMM ─────────────────────────────────────────
def conv_gemm(inp, W, b, stride=1):
    C_out,C_in,K_h,K_w = W.shape
    _,H,Ww = inp.shape
    oh=(H-K_h)//stride+1; ow=(Ww-K_w)//stride+1
    A = im2col(inp,K_h,K_w,stride)              # (oh*ow, C_in*K_h*K_w)
    B = W.reshape(C_out,-1).astype(np.int32)    # (C_out, C_in*K_h*K_w)
    R = np.clip(A@B.T + b, ACC_MIN, ACC_MAX)    # saturating GEMM
    return R.T.reshape(C_out,oh,ow).astype(np.int32)

# ── RELU + SATURATE ──────────────────────────────────────
def relu_sat(t):
    return np.clip(np.maximum(0,t),0,127).astype(np.int8)

# ── MAX POOL ─────────────────────────────────────────────
def maxpool(t, size=2, stride=2):
    C,H,W=t.shape
    oh=(H-size)//stride+1; ow=(W-size)//stride+1
    out=np.zeros((C,oh,ow),dtype=np.int8)
    for c in range(C):
        for y in range(oh):
            for x in range(ow):
                out[c,y,x]=np.max(
                    t[c,y*stride:y*stride+size,
                        x*stride:x*stride+size])
    return out

# ── FORWARD PASS ─────────────────────────────────────────
conv_out  = conv_gemm(input_img, weights, biases)
relu_out  = relu_sat(conv_out)
final_out = maxpool(relu_out)

# ── VERIFICATION ─────────────────────────────────────────
print(f"conv_out  shape: {conv_out.shape}  dtype: {conv_out.dtype}")
print(f"relu_out  shape: {relu_out.shape}  dtype: {relu_out.dtype}")
print(f"final_out shape: {final_out.shape} dtype: {final_out.dtype}")
print(f"Value range after pool: [{final_out.min()}, {final_out.max()}]")

# ── HEX EXPORT ───────────────────────────────────────────
def hex8(arr,f):
    with open(f,"w") as fh:
        [fh.write(f"{int(v)&0xFF:02X}\n") for v in arr.flatten()]
def hex32(arr,f):
    with open(f,"w") as fh:
        [fh.write(f"{int(v)&0xFFFFFFFF:08X}\n")
         for v in arr.flatten().astype(np.int32)]

hex8 (input_img,           "layer0_input.hex")
hex8 (weights,             "weights.hex")
hex32(biases,              "bias.hex")
hex32(conv_out,            "layer1_conv_out.hex")
hex8 (relu_out,            "layer2_relu_out.hex")
hex8 (final_out,           "layer3_pool_out.hex")

# ── IM2COL MATRIX EXPORT (feeds systolic array directly) ──
A_matrix = im2col(input_img, K_h, K_w)
B_matrix = weights.reshape(C_out,-1).astype(np.int8)
hex8(A_matrix, "gemm_A_matrix.hex")   # input to systolic array
hex8(B_matrix, "gemm_B_matrix.hex")   # weights loaded into array
print("All hex files exported. Golden model complete.")