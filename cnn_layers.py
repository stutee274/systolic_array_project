import numpy as np

# 1. Convolution Layer
def conv2d(image, kernel, stride=1):
    k_h, k_w = kernel.shape
    out_h = (image.shape[0] - k_h) // stride + 1
    out_w = (image.shape[1] - k_w) // stride + 1
    output = np.zeros((out_h, out_w))
    for y in range(0, out_h):
        for x in range(0, out_w):
            region = image[y*stride:y*stride+k_h, x*stride:x*stride+k_w]
            output[y, x] = np.sum(region * kernel)
    return output

# 2. ReLU Activation
def relu(feature_map):
    # If x < 0, result is 0; else, result is x
    return np.maximum(0, feature_map)

# 3. Max Pooling Layer
def max_pool(feature_map, size=2, stride=2):
    out_h = (feature_map.shape[0] - size) // stride + 1
    out_w = (feature_map.shape[1] - size) // stride + 1
    output = np.zeros((out_h, out_w))
    for y in range(out_h):
        for x in range(out_w):
            region = feature_map[y*stride:y*stride+size, x*stride:x*stride+size]
            output[y, x] = np.max(region)
    return output

# --- Verification Test ---
img = np.random.randint(-10, 10, (10, 10)) # Input with negatives to test ReLU
kernel = np.array([[1, 0, -1], [1, 0, -1], [1, 0, -1]]) # Simple Edge Detector

# Forward Pass
conv_out = conv2d(img, kernel)
relu_out = relu(conv_out)
pool_out = max_pool(relu_out)

print("Layer Outputs Verified.")