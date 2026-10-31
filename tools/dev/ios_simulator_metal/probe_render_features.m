// Offscreen GPU correctness probe. Compile for iOS Simulator; run only under
// the coordinated device owner. No game state, window, screenshots, or files.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <TargetConditionals.h>
#import <simd/simd.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static int fail(const char *stage, NSString *detail) {
    fprintf(stderr, "NATIVE_METAL_RENDER_PROBE %s: %s\n", stage,
            detail ? detail.UTF8String : "failed");
    return 1;
}

static BOOL finish(id<MTLCommandBuffer> command) {
    [command commit];
    [command waitUntilCompleted];
    if (command.status != MTLCommandBufferStatusCompleted) {
        fail("GPU command", command.error.localizedDescription);
        return NO;
    }
    return YES;
}

static id<MTLTexture> texture(id<MTLDevice> device, MTLPixelFormat format,
                             NSUInteger width, NSUInteger height,
                             MTLTextureUsage usage, MTLStorageMode storage) {
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format
                                                                              width:width
                                                                             height:height
                                                                          mipmapped:NO];
    d.usage = usage;
    d.storageMode = storage;
    return [device newTextureWithDescriptor:d];
}

// spvCubemapTo2DArrayFace and face + array_index * 6 match the existing
// thirdparty/spirv-cross/spirv_msl.cpp:6364-6401,12308-12318 implementation.
// CPU expectations below use the inverse face basis, not this projection.
static NSString *shaderSource(void) {
    return @"#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "vertex float4 fullscreen(uint id [[vertex_id]]) {\n"
    " const float2 p[3] = {float2(-1,-1),float2(3,-1),float2(-1,3)};\n"
    " return float4(p[id],0,1);\n"
    "}\n"
    "fragment float4 per_sample(uint sample [[sample_id]]) {\n"
    " const float4 c[4] = {float4(1,0,0,1),float4(0,1,0,1),"
    "float4(0,0,1,1),float4(1,1,1,1)}; return c[sample];\n"
    "}\n"
    "fragment float write_depth(float4 p [[position]]) [[depth(any)]] {\n"
    " return p.x < 2.0 ? 0.25 : 0.75;\n"
    "}\n"
    "kernel void shadow_compare(depth2d<float> depth [[texture(0)]],\n"
    " device float *result [[buffer(0)]], uint id [[thread_position_in_grid]]) {\n"
    " constexpr sampler s(coord::normalized,address::clamp_to_edge,"
    "filter::nearest,compare_func::less_equal);\n"
    " const float2 uv[4] = {float2(.25,.5),float2(.75,.5),"
    "float2(.25,.5),float2(.75,.5)};\n"
    " const float reference[4] = {.5,.5,.125,.875};\n"
    " result[id] = depth.sample_compare(s,uv[id],reference[id],level(0));\n"
    "}\n"
    "float3 spvCubemapTo2DArrayFace(float3 P) {\n"
    " float3 Coords = abs(P.xyz); float CubeFace=0,ProjectionAxis=0,u=0,v=0;\n"
    " if(Coords.x>=Coords.y && Coords.x>=Coords.z) {\n"
    " CubeFace=P.x>=0?0:1; ProjectionAxis=Coords.x;"
    "u=P.x>=0?-P.z:P.z; v=-P.y;\n"
    " } else if(Coords.y>=Coords.x && Coords.y>=Coords.z) {\n"
    " CubeFace=P.y>=0?2:3; ProjectionAxis=Coords.y;"
    "u=P.x; v=P.y>=0?P.z:-P.z;\n"
    " } else { CubeFace=P.z>=0?4:5; ProjectionAxis=Coords.z;"
    "u=P.z>=0?P.x:-P.x; v=-P.y; }\n"
    " u=.5*(u/ProjectionAxis+1); v=.5*(v/ProjectionAxis+1);\n"
    " return float3(u,v,CubeFace);\n"
    "}\n"
    "kernel void sample_cubes(texture2d_array<float> faces [[texture(0)]],\n"
    " const device float4 *directions [[buffer(0)]],"
    "device float4 *result [[buffer(1)]],uint id [[thread_position_in_grid]]) {\n"
    " constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::nearest);\n"
    " float4 d=directions[id]; float3 f=spvCubemapTo2DArrayFace(d.xyz);\n"
    " result[id]=faces.sample(s,f.xy,uint(f.z)+uint(d.w)*6u,level(0));\n"
    "}\n";
}

static vector_float4 direction(NSUInteger face, float u, float v, NSUInteger cube) {
    switch (face) {
        case 0: return (vector_float4){1,-v,-u,(float)cube};
        case 1: return (vector_float4){-1,-v,u,(float)cube};
        case 2: return (vector_float4){u,1,v,(float)cube};
        case 3: return (vector_float4){u,-1,-v,(float)cube};
        case 4: return (vector_float4){u,-v,1,(float)cube};
        default: return (vector_float4){-u,-v,-1,(float)cube};
    }
}

int main(void) {
    @autoreleasepool {
#if !TARGET_OS_SIMULATOR
        return fail("platform", @"Must run the genuine iOS Simulator build");
#endif
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device || ![device supportsTextureSampleCount:4])
            return fail("capability", @"Metal device with 4x MSAA required");
        NSError *error = nil;
        MTLCompileOptions *options = [MTLCompileOptions new];
        options.languageVersion = MTLLanguageVersion2_3;
        options.fastMathEnabled = NO;
        id<MTLLibrary> library = [device newLibraryWithSource:shaderSource() options:options error:&error];
        if (!library) return fail("MSL compile", error.localizedDescription);
        id<MTLCommandQueue> queue = [device newCommandQueue];
        if (!queue) return fail("queue", nil);

        // A real four-sample attachment and hardware resolve. Each sample gets
        // a different value: resolved RGBA must be (0.5,0.5,0.5,1), not any sample.
        MTLTextureDescriptor *msaaDesc = [MTLTextureDescriptor new];
        msaaDesc.textureType = MTLTextureType2DMultisample;
        msaaDesc.pixelFormat = MTLPixelFormatRGBA8Unorm;
        msaaDesc.width = msaaDesc.height = 8;
        msaaDesc.sampleCount = 4;
        msaaDesc.storageMode = MTLStorageModePrivate;
        msaaDesc.usage = MTLTextureUsageRenderTarget;
        id<MTLTexture> msaa = [device newTextureWithDescriptor:msaaDesc];
        id<MTLTexture> resolved = texture(device, MTLPixelFormatRGBA8Unorm, 8, 8,
                                         MTLTextureUsageRenderTarget, MTLStorageModeShared);
        if (!msaa || !resolved) return fail("MSAA textures", nil);
        MTLRenderPipelineDescriptor *rd = [MTLRenderPipelineDescriptor new];
        rd.vertexFunction = [library newFunctionWithName:@"fullscreen"];
        rd.fragmentFunction = [library newFunctionWithName:@"per_sample"];
        rd.rasterSampleCount = 4;
        rd.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
        id<MTLRenderPipelineState> rp = [device newRenderPipelineStateWithDescriptor:rd error:&error];
        if (!rp) return fail("MSAA pipeline", error.localizedDescription);
        MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture = msaa;
        pass.colorAttachments[0].resolveTexture = resolved;
        pass.colorAttachments[0].loadAction = MTLLoadActionClear;
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,0);
        pass.colorAttachments[0].storeAction = MTLStoreActionMultisampleResolve;
        id<MTLCommandBuffer> command = [queue commandBuffer];
        id<MTLRenderCommandEncoder> render = [command renderCommandEncoderWithDescriptor:pass];
        [render setRenderPipelineState:rp];
        [render drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        [render endEncoding];
        if (!finish(command)) return 2;
        uint8_t pixels[8*8*4];
        [resolved getBytes:pixels bytesPerRow:8*4 fromRegion:MTLRegionMake2D(0,0,8,8) mipmapLevel:0];
        for (NSUInteger i=0;i<64;i++) {
            if (abs((int)pixels[i*4]-128)>1 || abs((int)pixels[i*4+1]-128)>1 ||
                abs((int)pixels[i*4+2]-128)>1 || pixels[i*4+3]!=255)
                return fail("MSAA readback", [NSString stringWithFormat:@"pixel %lu: %u,%u,%u,%u",
                     (unsigned long)i,pixels[i*4],pixels[i*4+1],pixels[i*4+2],pixels[i*4+3]]);
        }

        // Populate an actual depth render target, then exercise comparison
        // sampling with both lit and shadowed references on both depth values.
        id<MTLTexture> depth = texture(device, MTLPixelFormatDepth32Float, 4, 4,
                   MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead, MTLStorageModePrivate);
        if (!depth) return fail("depth texture", nil);
        rd = [MTLRenderPipelineDescriptor new];
        rd.vertexFunction = [library newFunctionWithName:@"fullscreen"];
        rd.fragmentFunction = [library newFunctionWithName:@"write_depth"];
        rd.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
        rp = [device newRenderPipelineStateWithDescriptor:rd error:&error];
        if (!rp) return fail("depth pipeline", error.localizedDescription);
        MTLDepthStencilDescriptor *ds = [MTLDepthStencilDescriptor new];
        ds.depthCompareFunction = MTLCompareFunctionAlways;
        ds.depthWriteEnabled = YES;
        pass = [MTLRenderPassDescriptor renderPassDescriptor];
        pass.depthAttachment.texture = depth;
        pass.depthAttachment.loadAction = MTLLoadActionClear;
        pass.depthAttachment.clearDepth = 1;
        pass.depthAttachment.storeAction = MTLStoreActionStore;
        command = [queue commandBuffer];
        render = [command renderCommandEncoderWithDescriptor:pass];
        [render setRenderPipelineState:rp];
        [render setDepthStencilState:[device newDepthStencilStateWithDescriptor:ds]];
        [render drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        [render endEncoding];
        id<MTLComputePipelineState> cp = [device newComputePipelineStateWithFunction:
                 [library newFunctionWithName:@"shadow_compare"] error:&error];
        if (!cp) return fail("shadow comparison pipeline", error.localizedDescription);
        id<MTLBuffer> shadowOut = [device newBufferWithLength:4*sizeof(float)
                                                    options:MTLResourceStorageModeShared];
        memset(shadowOut.contents,0xff,shadowOut.length);
        id<MTLComputeCommandEncoder> compute = [command computeCommandEncoder];
        [compute setComputePipelineState:cp]; [compute setTexture:depth atIndex:0];
        [compute setBuffer:shadowOut offset:0 atIndex:0];
        [compute dispatchThreadgroups:MTLSizeMake(1,1,1) threadsPerThreadgroup:MTLSizeMake(4,1,1)];
        [compute endEncoding];
        if (!finish(command)) return 3;
        const float expectedShadow[4] = {0,1,1,0};
        const float *shadow = shadowOut.contents;
        for (NSUInteger i=0;i<4;i++)
            if (!isfinite(shadow[i]) || fabsf(shadow[i]-expectedShadow[i])>0.0001f)
                return fail("shadow comparison readback", [NSString stringWithFormat:@"case %lu: %f expected %f",
                            (unsigned long)i,shadow[i],expectedShadow[i]]);

        // Two cube elements represented by twelve 2D-array slices. Distinct
        // face and xy colors catch wrong face, orientation, or cube indexing.
        MTLTextureDescriptor *arrayDesc = [MTLTextureDescriptor new];
        arrayDesc.textureType = MTLTextureType2DArray;
        arrayDesc.pixelFormat = MTLPixelFormatRGBA8Unorm;
        arrayDesc.width = arrayDesc.height = 4; arrayDesc.arrayLength = 12;
        arrayDesc.storageMode = MTLStorageModeShared;
        arrayDesc.usage = MTLTextureUsageShaderRead;
        id<MTLTexture> array = [device newTextureWithDescriptor:arrayDesc];
        if (!array) return fail("cube-emulation array", nil);
        for (NSUInteger layer=0;layer<12;layer++) {
            uint8_t data[4*4*4];
            for (NSUInteger y=0;y<4;y++) for (NSUInteger x=0;x<4;x++) {
                NSUInteger at=(y*4+x)*4;
                data[at]=13+17*layer; data[at+1]=20+50*x; data[at+2]=30+50*y; data[at+3]=255;
            }
            [array replaceRegion:MTLRegionMake2D(0,0,4,4) mipmapLevel:0 slice:layer
                       withBytes:data bytesPerRow:16 bytesPerImage:64];
        }
        const NSUInteger cases=60;
        vector_float4 directions[cases], expected[cases];
        const float uv[5][2]={{-.75f,-.75f},{.75f,-.75f},{-.75f,.75f},{.75f,.75f},{0,0}};
        for (NSUInteger cube=0;cube<2;cube++) for (NSUInteger face=0;face<6;face++)
            for (NSUInteger point=0;point<5;point++) {
                NSUInteger at=(cube*6+face)*5+point;
                directions[at]=direction(face,uv[point][0],uv[point][1],cube);
                NSUInteger x=(NSUInteger)(2*(uv[point][0]+1)),y=(NSUInteger)(2*(uv[point][1]+1));
                expected[at]=(vector_float4){(13+17*(cube*6+face))/255.f,(20+50*x)/255.f,(30+50*y)/255.f,1};
            }
        id<MTLBuffer> cubeIn=[device newBufferWithBytes:directions length:sizeof(directions)
                                               options:MTLResourceStorageModeShared];
        id<MTLBuffer> cubeOut=[device newBufferWithLength:sizeof(expected) options:MTLResourceStorageModeShared];
        memset(cubeOut.contents,0xff,cubeOut.length);
        cp=[device newComputePipelineStateWithFunction:[library newFunctionWithName:@"sample_cubes"] error:&error];
        if (!cp) return fail("cube-emulation pipeline",error.localizedDescription);
        command=[queue commandBuffer]; compute=[command computeCommandEncoder];
        [compute setComputePipelineState:cp]; [compute setTexture:array atIndex:0];
        [compute setBuffer:cubeIn offset:0 atIndex:0]; [compute setBuffer:cubeOut offset:0 atIndex:1];
        [compute dispatchThreadgroups:MTLSizeMake(cases,1,1) threadsPerThreadgroup:MTLSizeMake(1,1,1)];
        [compute endEncoding];
        if (!finish(command)) return 4;
        const vector_float4 *actual=cubeOut.contents;
        for (NSUInteger i=0;i<cases;i++) for (NSUInteger c=0;c<4;c++)
            if (!isfinite(actual[i][c]) || fabsf(actual[i][c]-expected[i][c])>1.f/255.f)
                return fail("cube-emulation readback",[NSString stringWithFormat:@"case %lu channel %lu: %f expected %f",
                            (unsigned long)i,(unsigned long)c,actual[i][c],expected[i][c]]);

        NSDictionary *result=@{@"status":@"gpu_render_features_passed",@"native_simulator_probe":@YES,
            @"device":device.name,@"msaa_samples":@4,@"resolved_pixels_verified":@64,
            @"shadow_compare_cases_verified":@4,@"cube_elements":@2,@"array_slices":@12,
            @"cube_face_uv_cases_verified":@(cases),@"native_cube_array_attempted":@NO,
            @"spirv_cross_emulation_math":@YES,@"game_verified":@NO,
            @"cube_seam_filtering_verified":@NO,@"mipmap_filtering_verified":@NO};
        NSData *json=[NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingSortedKeys error:&error];
        puts([[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding].UTF8String);
    }
    return 0;
}
