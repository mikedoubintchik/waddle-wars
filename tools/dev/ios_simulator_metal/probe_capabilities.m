#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) { fprintf(stderr, "NATIVE_METAL_PROBE no Metal device\n"); return 2; }
        NSError *error = nil;
        NSString *source = @"#include <metal_stdlib>\nusing namespace metal;\nkernel void probe(device uint *output [[buffer(0)]], uint tid [[thread_position_in_grid]]) { output[tid] = tid * 7 + 3; }";
        id<MTLLibrary> library = [device newLibraryWithSource:source options:nil error:&error];
        if (!library) { fprintf(stderr, "NATIVE_METAL_PROBE compile failed: %s\n", error.localizedDescription.UTF8String); return 3; }
        id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction:[library newFunctionWithName:@"probe"] error:&error];
        if (!pipeline) { fprintf(stderr, "NATIVE_METAL_PROBE pipeline failed: %s\n", error.localizedDescription.UTF8String); return 4; }
        id<MTLCommandQueue> queue = [device newCommandQueue];
        id<MTLBuffer> buffer = [device newBufferWithLength:64 * sizeof(uint32_t) options:MTLResourceStorageModeShared];
        id<MTLCommandBuffer> command = [queue commandBuffer];
        id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
        [encoder setComputePipelineState:pipeline];
        [encoder setBuffer:buffer offset:0 atIndex:0];
        [encoder dispatchThreadgroups:MTLSizeMake(1,1,1) threadsPerThreadgroup:MTLSizeMake(64,1,1)];
        [encoder endEncoding]; [command commit]; [command waitUntilCompleted];
        if (command.status != MTLCommandBufferStatusCompleted) { fprintf(stderr, "NATIVE_METAL_PROBE dispatch failed: %s\n", command.error.localizedDescription.UTF8String); return 5; }
        uint32_t *values = buffer.contents;
        for (uint32_t i = 0; i < 64; ++i) if (values[i] != i * 7 + 3) { fprintf(stderr,"NATIVE_METAL_PROBE wrong GPU output\n"); return 6; }
        NSMutableDictionary *families = [NSMutableDictionary dictionary];
        for (NSInteger family = 1001; family <= 1009; family++) families[[NSString stringWithFormat:@"Apple%ld", (long)(family-1000)]] = @([device supportsFamily:(MTLGPUFamily)family]);
        families[@"Mac2"] = @([device supportsFamily:MTLGPUFamilyMac2]);
        MTLTextureDescriptor *array = [MTLTextureDescriptor new];
        array.textureType = MTLTextureType2DArray; array.pixelFormat = MTLPixelFormatRGBA8Unorm;
        array.width = 4; array.height = 4; array.arrayLength = 12; array.mipmapLevelCount = 1;
        array.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
        array.storageMode = MTLStorageModePrivate;
        id<MTLTexture> arrayTexture = [device newTextureWithDescriptor:array];
        NSMutableDictionary *msaa = [NSMutableDictionary dictionary];
        for (NSUInteger count = 1; count <= 8; count *= 2) msaa[[NSString stringWithFormat:@"%lu", (unsigned long)count]] = @([device supportsTextureSampleCount:count]);
        NSDictionary *result = @{ @"families": families, @"argument_buffers_tier": @(device.argumentBuffersSupport), @"native_cube_array_attempted": @NO, @"array_2d_12_layers_allocated": @(arrayTexture != nil), @"msaa_samples": msaa, @"status": @"gpu_compile_and_compute_passed", @"device": device.name, @"verified_values": @64, @"metal3": @([device supportsFamily:MTLGPUFamilyMetal3]), @"apple7": @([device supportsFamily:MTLGPUFamilyApple7]), @"native_simulator_probe": @YES, @"game_verified": @NO };
        NSData *json = [NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingSortedKeys error:&error];
        puts([[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding].UTF8String);
    }
    return 0;
}
