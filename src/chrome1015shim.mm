#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#import <CoreVideo/CoreVideo.h>
#import <CoreServices/CoreServices.h>
#import <Security/Security.h>
#import <objc/runtime.h>
#import <mach/mach.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <sys/sysctl.h>

#define DYLD_INTERPOSE(_replacement, _replacee) \
   __attribute__((used)) static struct { const void *replacement; const void *replacee; } _interpose_##_replacee \
   __attribute__((section("__DATA,__interpose"))) = { (const void *)(unsigned long)&_replacement, (const void *)(unsigned long)&_replacee };

static int my_sysctlbyname(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    if (name && (strcmp(name, "sysctl.proc_translated") == 0 || strcmp(name, "kern.hv_vmm_present") == 0)) {
        if (oldp && oldlenp && *oldlenp >= sizeof(int)) {
            *(int *)oldp = 0;
            *oldlenp = sizeof(int);
        } else if (oldlenp) {
            *oldlenp = sizeof(int);
        }
        return 0;
    }
    return sysctlbyname(name, oldp, oldlenp, newp, newlen);
}
DYLD_INTERPOSE(my_sysctlbyname, sysctlbyname);

// Set separate user data dir so Chrome Remake can run alongside Google Chrome 128
__attribute__((constructor))
static void init_chrome_remake_env(void) {
    if (!getenv("CHROME_USER_DATA_DIR")) {
        const char *home = getenv("HOME");
        if (home) {
            char buf[1024];
            snprintf(buf, sizeof(buf), "%s/Library/Application Support/Chrome Remake", home);
            setenv("CHROME_USER_DATA_DIR", buf, 0);
        }
    }
}

// ---------------- UniformTypeIdentifiers ----------------
extern NSString * const UTTagClassFilenameExtension = @"public.filename-extension";
extern NSString * const UTTagClassMIMEType = @"public.mime-type";

@interface UTType : NSObject <NSCopying, NSSecureCoding>
@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly, nullable, copy) NSString *preferredFilenameExtension;
@property (nonatomic, readonly, nullable, copy) NSString *preferredMIMEType;
@property (nonatomic, readonly, getter=isDeclared) BOOL declared;
@property (nonatomic, readonly, getter=isDynamic) BOOL dynamic;
@property (nonatomic, readonly, getter=isPublicType) BOOL publicType;
+ (nullable instancetype)typeWithIdentifier:(NSString *)identifier;
+ (nullable instancetype)typeWithFilenameExtension:(NSString *)filenameExtension;
+ (nullable instancetype)typeWithFilenameExtension:(NSString *)filenameExtension conformingToType:(UTType *)supertype;
+ (nullable instancetype)typeWithMIMEType:(NSString *)mimeType;
+ (nullable instancetype)typeWithMIMEType:(NSString *)mimeType conformingToType:(UTType *)supertype;
+ (nullable instancetype)typeWithTag:(NSString *)tag tagClass:(NSString *)tagClass conformingToType:(nullable UTType *)supertype;
+ (NSArray<UTType *> *)typesWithTag:(NSString *)tag tagClass:(NSString *)tagClass conformingToType:(nullable UTType *)supertype;
+ (instancetype)exportedTypeWithIdentifier:(NSString *)identifier;
+ (instancetype)exportedTypeWithIdentifier:(NSString *)identifier conformingToType:(UTType *)parentType;
+ (instancetype)importedTypeWithIdentifier:(NSString *)identifier;
+ (instancetype)importedTypeWithIdentifier:(NSString *)identifier conformingToType:(UTType *)parentType;
- (BOOL)conformsToType:(UTType *)type;
- (BOOL)isSubtypeOfType:(UTType *)type;
- (BOOL)isSupertypeOfType:(UTType *)type;
@end

@implementation UTType
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithIdentifier:(NSString *)identifier {
    if ((self = [super init])) {
        _identifier = [identifier copy];
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *ident = [coder decodeObjectOfClass:[NSString class] forKey:@"identifier"];
    return [self initWithIdentifier:ident ?: @"public.data"];
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:_identifier forKey:@"identifier"];
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)isEqual:(id)other {
    if (other == self) return YES;
    if (![other isKindOfClass:[UTType class]]) return NO;
    return [_identifier isEqualToString:((UTType *)other).identifier];
}
- (NSUInteger)hash { return [_identifier hash]; }
- (NSString *)description { return _identifier; }
- (BOOL)isDeclared { return YES; }
- (BOOL)isDynamic { return [_identifier hasPrefix:@"dyn."]; }
- (BOOL)isPublicType { return [_identifier hasPrefix:@"public."]; }
- (NSString *)preferredFilenameExtension {
    CFStringRef ext = UTTypeCopyPreferredTagWithClass((__bridge CFStringRef)_identifier, kUTTagClassFilenameExtension);
    return CFBridgingRelease(ext);
}
- (NSString *)preferredMIMEType {
    CFStringRef mime = UTTypeCopyPreferredTagWithClass((__bridge CFStringRef)_identifier, kUTTagClassMIMEType);
    return CFBridgingRelease(mime);
}
- (BOOL)conformsToType:(UTType *)type {
    if (!type) return NO;
    return UTTypeConformsTo((__bridge CFStringRef)_identifier, (__bridge CFStringRef)type.identifier);
}
- (BOOL)isSubtypeOfType:(UTType *)type { return [self conformsToType:type]; }
- (BOOL)isSupertypeOfType:(UTType *)type { return [type conformsToType:self]; }
+ (instancetype)typeWithIdentifier:(NSString *)identifier {
    return identifier ? [[self alloc] initWithIdentifier:identifier] : nil;
}
+ (instancetype)typeWithTag:(NSString *)tag tagClass:(NSString *)tagClass conformingToType:(UTType *)supertype {
    if (!tag || !tagClass) return nil;
    CFStringRef cfTagClass = [tagClass isEqualToString:UTTagClassMIMEType] ? kUTTagClassMIMEType : kUTTagClassFilenameExtension;
    CFStringRef uti = UTTypeCreatePreferredIdentifierForTag(cfTagClass, (__bridge CFStringRef)tag, (__bridge CFStringRef)supertype.identifier);
    NSString *ident = CFBridgingRelease(uti);
    return ident ? [[self alloc] initWithIdentifier:ident] : nil;
}
+ (NSArray<UTType *> *)typesWithTag:(NSString *)tag tagClass:(NSString *)tagClass conformingToType:(UTType *)supertype {
    UTType *t = [self typeWithTag:tag tagClass:tagClass conformingToType:supertype];
    return t ? @[t] : @[];
}
+ (instancetype)typeWithFilenameExtension:(NSString *)ext {
    return [self typeWithTag:ext tagClass:UTTagClassFilenameExtension conformingToType:nil];
}
+ (instancetype)typeWithFilenameExtension:(NSString *)ext conformingToType:(UTType *)supertype {
    return [self typeWithTag:ext tagClass:UTTagClassFilenameExtension conformingToType:supertype];
}
+ (instancetype)typeWithMIMEType:(NSString *)mime {
    return [self typeWithTag:mime tagClass:UTTagClassMIMEType conformingToType:nil];
}
+ (instancetype)typeWithMIMEType:(NSString *)mime conformingToType:(UTType *)supertype {
    return [self typeWithTag:mime tagClass:UTTagClassMIMEType conformingToType:supertype];
}
+ (instancetype)exportedTypeWithIdentifier:(NSString *)identifier { return [self typeWithIdentifier:identifier]; }
+ (instancetype)exportedTypeWithIdentifier:(NSString *)identifier conformingToType:(UTType *)parentType { return [self typeWithIdentifier:identifier]; }
+ (instancetype)importedTypeWithIdentifier:(NSString *)identifier { return [self typeWithIdentifier:identifier]; }
+ (instancetype)importedTypeWithIdentifier:(NSString *)identifier conformingToType:(UTType *)parentType { return [self typeWithIdentifier:identifier]; }
@end

UTType *UTTypeContent = nil;
UTType *UTTypeHTML = nil;
UTType *UTTypeImage = nil;
UTType *UTTypeInternetLocation = nil;
UTType *UTTypeInternetShortcut = nil;
UTType *UTTypePNG = nil;
UTType *UTTypeSVG = nil;
UTType *UTTypeUTF8PlainText = nil;

__attribute__((constructor))
static void init_uttypes(void) {
    UTTypeContent = [[UTType alloc] initWithIdentifier:@"public.content"];
    UTTypeHTML = [[UTType alloc] initWithIdentifier:@"public.html"];
    UTTypeImage = [[UTType alloc] initWithIdentifier:@"public.image"];
    UTTypeInternetLocation = [[UTType alloc] initWithIdentifier:@"com.apple.internet-location"];
    UTTypeInternetShortcut = [[UTType alloc] initWithIdentifier:@"com.apple.internet-location"];
    UTTypePNG = [[UTType alloc] initWithIdentifier:@"public.png"];
    UTTypeSVG = [[UTType alloc] initWithIdentifier:@"public.svg-image"];
    UTTypeUTF8PlainText = [[UTType alloc] initWithIdentifier:@"public.utf8-plain-text"];
}

// ---------------- Accessibility ----------------
@interface AXCustomContent : NSObject <NSCopying, NSSecureCoding>
@property (nonatomic, copy) NSString *label;
@property (nonatomic, copy) NSString *value;
@property (nonatomic, copy) NSAttributedString *attributedLabel;
@property (nonatomic, copy) NSAttributedString *attributedValue;
@property (nonatomic) NSUInteger importance;
+ (instancetype)customContentWithLabel:(NSString *)label value:(NSString *)value;
+ (instancetype)customContentWithAttributedLabel:(NSAttributedString *)label attributedValue:(NSAttributedString *)value;
@end
@implementation AXCustomContent
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder { return [super init]; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (id)copyWithZone:(NSZone *)zone { return self; }
+ (instancetype)customContentWithLabel:(NSString *)label value:(NSString *)value {
    AXCustomContent *c = [[self alloc] init];
    c.label = label;
    c.value = value;
    return c;
}
+ (instancetype)customContentWithAttributedLabel:(NSAttributedString *)label attributedValue:(NSAttributedString *)value {
    AXCustomContent *c = [[self alloc] init];
    c.attributedLabel = label;
    c.attributedValue = value;
    return c;
}
@end

// ---------------- AppKit Categories for 11.0+ Selectors ----------------
@implementation NSImage (Chrome1015Shim)
+ (nullable instancetype)imageWithSystemSymbolName:(NSString *)symbolName accessibilityDescription:(nullable NSString *)description {
    NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
    [img setTemplate:YES];
    return img;
}
+ (nullable instancetype)imageWithSystemSymbolName:(NSString *)symbolName variableValue:(double)value accessibilityDescription:(nullable NSString *)description {
    NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
    [img setTemplate:YES];
    return img;
}
- (nullable instancetype)imageWithSymbolConfiguration:(id)configuration {
    return self;
}
@end

@implementation NSAppearance (Chrome1015Shim)
- (void)performAsCurrentDrawingAppearance:(void (NS_NOESCAPE ^)(void))block {
    NSAppearance *prev = [NSAppearance currentAppearance];
    [NSAppearance setCurrentAppearance:self];
    if (block) block();
    [NSAppearance setCurrentAppearance:prev];
}
@end

@implementation NSScreen (Chrome1015Shim)
- (NSTimeInterval)minimumRefreshInterval { return 1.0 / 60.0; }
- (NSTimeInterval)maximumRefreshInterval { return 1.0 / 60.0; }
- (NSTimeInterval)displayUpdateGranularity { return 1.0 / 60.0; }
- (NSInteger)maximumFramesPerSecond { return 60; }
@end

@implementation NSObject (Chrome1015MetalShim)
- (BOOL)supports32BitFloatFiltering { return NO; }
- (BOOL)supportsBCTextureCompression { return YES; }
- (BOOL)supportsQueryTextureLOD { return NO; }
- (BOOL)supportsPullModelInterpolation { return NO; }
- (BOOL)supportsShaderBarycentricCoordinates { return NO; }
- (BOOL)supportsRaytracing { return NO; }
- (BOOL)supportsFunctionPointers { return NO; }
- (BOOL)supportsDynamicLibraries { return NO; }
- (BOOL)supportsCounterSampling:(NSUInteger)samplingPoint { return NO; }
@end

@implementation NSWorkspace (Chrome1015Shim)
- (nullable NSURL *)URLForApplicationToOpenContentType:(UTType *)contentType {
    if (!contentType) return nil;
    CFURLRef url = LSCopyDefaultApplicationURLForContentType((__bridge CFStringRef)contentType.identifier, kLSRolesAll, NULL);
    return CFBridgingRelease(url);
}
- (NSArray<NSURL *> *)URLsForApplicationsToOpenContentType:(UTType *)contentType {
    NSURL *u = [self URLForApplicationToOpenContentType:contentType];
    return u ? @[u] : @[];
}
- (NSImage *)iconForContentType:(UTType *)contentType {
    return [self iconForFileType:contentType.identifier ?: @"public.data"];
}
@end

// ---------------- AppKit ----------------
@interface NSPreviewRepresentingActivityItem : NSObject
- (instancetype)initWithItem:(id)item title:(nullable NSString *)title imageProvider:(nullable NSItemProvider *)imageProvider iconProvider:(nullable NSItemProvider *)iconProvider;
@end
@implementation NSPreviewRepresentingActivityItem
- (instancetype)initWithItem:(id)item title:(NSString *)title imageProvider:(NSItemProvider *)imageProvider iconProvider:(NSItemProvider *)iconProvider {
    return [super init];
}
@end

// ---------------- AuthenticationServices ----------------
extern NSString * const ASAuthorizationPublicKeyCredentialAttestationKindNone = @"none";
extern NSString * const ASAuthorizationPublicKeyCredentialUserVerificationPreferenceDiscouraged = @"discouraged";
extern NSString * const ASAuthorizationPublicKeyCredentialUserVerificationPreferencePreferred = @"preferred";
extern NSString * const ASAuthorizationPublicKeyCredentialUserVerificationPreferenceRequired = @"required";

@interface ASAuthorizationPlatformPublicKeyCredentialAssertion : NSObject @end
@implementation ASAuthorizationPlatformPublicKeyCredentialAssertion @end

@interface ASAuthorizationPlatformPublicKeyCredentialDescriptor : NSObject
- (instancetype)initWithCredentialID:(NSData *)credentialID;
@end
@implementation ASAuthorizationPlatformPublicKeyCredentialDescriptor
- (instancetype)initWithCredentialID:(NSData *)credentialID { return [super init]; }
@end

@interface ASAuthorizationPlatformPublicKeyCredentialProvider : NSObject
- (instancetype)initWithRelyingPartyIdentifier:(NSString *)relyingPartyIdentifier;
@end
@implementation ASAuthorizationPlatformPublicKeyCredentialProvider
- (instancetype)initWithRelyingPartyIdentifier:(NSString *)relyingPartyIdentifier { return [super init]; }
@end

@interface ASAuthorizationPlatformPublicKeyCredentialRegistration : NSObject @end
@implementation ASAuthorizationPlatformPublicKeyCredentialRegistration @end

// ---------------- CoreAudio ----------------
@interface CATapDescription : NSObject
- (instancetype)initStereoMixdownOfProcesses:(NSArray<NSNumber *> *)processesObjectIDsToIncludeInTap;
- (instancetype)initStereoGlobalTapButExcludeProcesses:(NSArray<NSNumber *> *)processesObjectIDsToExcludeFromTap;
@end
@implementation CATapDescription
- (instancetype)initStereoMixdownOfProcesses:(NSArray<NSNumber *> *)p { return [super init]; }
- (instancetype)initStereoGlobalTapButExcludeProcesses:(NSArray<NSNumber *> *)p { return [super init]; }
@end

// ---------------- CoreFoundation ----------------
extern NSString * const NSURLContentTypeKey = @"NSURLContentTypeKey";

// ---------------- CoreGraphics ----------------
extern "C" {
bool CGPreflightScreenCaptureAccess(void) { return true; }
bool CGRequestScreenCaptureAccess(void) { return true; }
CFStringRef kCGColorSpaceITUR_2100_HLG = CFSTR("kCGColorSpaceITUR_2100_HLG");
CFStringRef kCGColorSpaceITUR_2100_PQ = CFSTR("kCGColorSpaceITUR_2100_PQ");

// ---------------- CoreMIDI ----------------
void *MIDIEventListAdd(void *evtlist, size_t listSize, void *curPacket, uint64_t time, size_t wordCount, const uint32_t *words) { return NULL; }
void *MIDIEventListInit(void *evtlist, uint32_t protocol) { return NULL; }
int32_t MIDIInputPortCreateWithProtocol(uint32_t client, CFStringRef portName, uint32_t protocol, uint32_t *outPort, void (^receiveBlock)(const void *, void *)) { return -1; }
int32_t MIDISendEventList(uint32_t port, uint32_t dest, const void *evtlist) { return -1; }

// ---------------- CoreText ----------------
CFArrayRef CTFontCopyVariationAxesInternal(CTFontRef font) {
    return CTFontCopyVariationAxes(font);
}

// ---------------- CoreVideo ----------------
CFTypeRef CVBufferCopyAttachment(CVBufferRef buffer, CFStringRef key, CVAttachmentMode *attachmentMode) {
    CFTypeRef val = CVBufferGetAttachment(buffer, key, attachmentMode);
    if (val) CFRetain(val);
    return val;
}
Boolean CVBufferHasAttachment(CVBufferRef buffer, CFStringRef key) {
    return CVBufferGetAttachment(buffer, key, NULL) != NULL;
}
Boolean CVIsCompressedPixelFormatAvailable(OSType pixelFormatType) {
    return false;
}
CFStringRef kCVImageBufferAmbientViewingEnvironmentKey = CFSTR("AmbientViewingEnvironment");
}

// ---------------- GameController ----------------
extern const float GCHapticDurationInfinite = 1e9f;
extern NSString * const GCHapticsLocalityDefault = @"GCHapticsLocalityDefault";
extern NSString * const GCHapticsLocalityLeftHandle = @"GCHapticsLocalityLeftHandle";
extern NSString * const GCHapticsLocalityLeftTrigger = @"GCHapticsLocalityLeftTrigger";
extern NSString * const GCHapticsLocalityRightHandle = @"GCHapticsLocalityRightHandle";
extern NSString * const GCHapticsLocalityRightTrigger = @"GCHapticsLocalityRightTrigger";

@interface GCDualSenseGamepad : NSObject @end
@implementation GCDualSenseGamepad @end
@interface GCDualShockGamepad : NSObject @end
@implementation GCDualShockGamepad @end
@interface GCXboxGamepad : NSObject @end
@implementation GCXboxGamepad @end

static void shim_setShouldMonitorBackgroundEvents(id self, SEL _cmd, BOOL flag) {}
static BOOL shim_shouldMonitorBackgroundEvents(id self, SEL _cmd) { return NO; }

__attribute__((constructor))
static void init_gamecontroller_shim(void) {
    Class gcMeta = objc_getMetaClass("GCController");
    if (gcMeta) {
        class_addMethod(gcMeta, @selector(setShouldMonitorBackgroundEvents:),
                        (IMP)shim_setShouldMonitorBackgroundEvents, "v@:B");
        class_addMethod(gcMeta, @selector(shouldMonitorBackgroundEvents),
                        (IMP)shim_shouldMonitorBackgroundEvents, "B@:");
    }
}

// ---------------- IOKit ----------------
extern "C" {
extern const mach_port_t kIOMainPortDefault = 0;
}

// ---------------- LocalAuthenticationEmbeddedUI ----------------
@interface LAAuthenticationView : NSView
- (instancetype)initWithContext:(id)context;
@end
@implementation LAAuthenticationView
- (instancetype)initWithContext:(id)context { return [super initWithFrame:NSZeroRect]; }
@end

// ---------------- Metal ----------------
@interface MTLBlitPassDescriptor : NSObject <NSCopying>
+ (instancetype)blitPassDescriptor;
@end
@implementation MTLBlitPassDescriptor
- (id)copyWithZone:(NSZone *)zone { return [[MTLBlitPassDescriptor alloc] init]; }
+ (instancetype)blitPassDescriptor { return [[self alloc] init]; }
@end

@interface MTLComputePassDescriptor : NSObject <NSCopying>
+ (instancetype)computePassDescriptor;
@end
@implementation MTLComputePassDescriptor
- (id)copyWithZone:(NSZone *)zone { return [[MTLComputePassDescriptor alloc] init]; }
+ (instancetype)computePassDescriptor { return [[self alloc] init]; }
@end

// ---------------- Security ----------------
extern "C" {
CFArrayRef SecTrustCopyCertificateChain(SecTrustRef trust) {
    if (!trust) return NULL;
    CFIndex count = SecTrustGetCertificateCount(trust);
    CFMutableArrayRef arr = CFArrayCreateMutable(kCFAllocatorDefault, count, &kCFTypeArrayCallBacks);
    for (CFIndex i = 0; i < count; i++) {
        SecCertificateRef cert = SecTrustGetCertificateAtIndex(trust, i);
        if (cert) CFArrayAppendValue(arr, cert);
    }
    return arr;
}

// ---------------- VideoToolbox ----------------
void VTRegisterSupplementalVideoDecoderIfAvailable(uint32_t codecType) {}
CFStringRef kVTCompressionPropertyKey_BaseLayerFrameRateFraction = CFSTR("BaseLayerFrameRateFraction");
CFStringRef kVTCompressionPropertyKey_HDRMetadataInsertionMode = CFSTR("HDRMetadataInsertionMode");
CFStringRef kVTCompressionPropertyKey_OutputBitDepth = CFSTR("OutputBitDepth");
CFStringRef kVTCompressionPropertyKey_ReferenceBufferCount = CFSTR("ReferenceBufferCount");
CFStringRef kVTEncodeFrameOptionKey_BaseFrameQP = CFSTR("BaseFrameQP");
CFStringRef kVTHDRMetadataInsertionMode_Auto = CFSTR("Auto");
CFStringRef kVTProfileLevel_HEVC_Main42210_AutoLevel = CFSTR("HEVC_Main42210_AutoLevel");
CFStringRef kVTVideoEncoderSpecification_EnableLowLatencyRateControl = CFSTR("EnableLowLatencyRateControl");

// ---------------- libSystem ----------------
int posix_spawnattr_set_csm_np(void *attr, uint32_t flags) { return 0; }
int task_create_identity_token(mach_port_t task, mach_port_t *token) {
    if (token) *token = task;
    return 0;
}
int task_identity_token_get_task_port(mach_port_t token, int flavor, mach_port_t *port) {
    if (port) *port = token;
    return 0;
}
}
