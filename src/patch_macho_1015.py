import os
import sys
import struct
import subprocess
import shutil

APP = sys.argv[1] if len(sys.argv) > 1 else "/Users/imac/vscode/chrome_remake/Chrome Remake.app"
VER = sys.argv[2] if len(sys.argv) > 2 else "158.0.8127.108"
FW_DIR = os.path.join(APP, "Contents/Frameworks/Google Chrome Framework.framework/Versions", VER)
SHIM_NAME = "libchrome1015shim.dylib"

# Missing symbols that need to be redirected from system frameworks to our shim
MISSING_SYMBOLS = {
    b"_OBJC_CLASS_$_AXCustomContent",
    b"_OBJC_CLASS_$_NSPreviewRepresentingActivityItem",
    b"_ASAuthorizationPublicKeyCredentialAttestationKindNone",
    b"_ASAuthorizationPublicKeyCredentialUserVerificationPreferenceDiscouraged",
    b"_ASAuthorizationPublicKeyCredentialUserVerificationPreferencePreferred",
    b"_ASAuthorizationPublicKeyCredentialUserVerificationPreferenceRequired",
    b"_OBJC_CLASS_$_ASAuthorizationPlatformPublicKeyCredentialAssertion",
    b"_OBJC_CLASS_$_ASAuthorizationPlatformPublicKeyCredentialDescriptor",
    b"_OBJC_CLASS_$_ASAuthorizationPlatformPublicKeyCredentialProvider",
    b"_OBJC_CLASS_$_ASAuthorizationPlatformPublicKeyCredentialRegistration",
    b"_OBJC_CLASS_$_CATapDescription",
    b"_NSURLContentTypeKey",
    b"_CGPreflightScreenCaptureAccess",
    b"_CGRequestScreenCaptureAccess",
    b"_kCGColorSpaceITUR_2100_HLG",
    b"_kCGColorSpaceITUR_2100_PQ",
    b"_MIDIEventListAdd",
    b"_MIDIEventListInit",
    b"_MIDIInputPortCreateWithProtocol",
    b"_MIDISendEventList",
    b"_CTFontCopyVariationAxesInternal",
    b"_CVBufferCopyAttachment",
    b"_CVBufferHasAttachment",
    b"_CVIsCompressedPixelFormatAvailable",
    b"_kCVImageBufferAmbientViewingEnvironmentKey",
    b"_GCHapticDurationInfinite",
    b"_GCHapticsLocalityDefault",
    b"_GCHapticsLocalityLeftHandle",
    b"_GCHapticsLocalityLeftTrigger",
    b"_GCHapticsLocalityRightHandle",
    b"_GCHapticsLocalityRightTrigger",
    b"_OBJC_CLASS_$_GCDualSenseGamepad",
    b"_OBJC_CLASS_$_GCDualShockGamepad",
    b"_OBJC_CLASS_$_GCXboxGamepad",
    b"_kIOMainPortDefault",
    b"_OBJC_CLASS_$_LAAuthenticationView",
    b"_OBJC_CLASS_$_MTLBlitPassDescriptor",
    b"_OBJC_CLASS_$_MTLComputePassDescriptor",
    b"_SecTrustCopyCertificateChain",
    b"_OBJC_CLASS_$_UTType",
    b"_UTTagClassFilenameExtension",
    b"_UTTagClassMIMEType",
    b"_UTTypeContent",
    b"_UTTypeHTML",
    b"_UTTypeImage",
    b"_UTTypeInternetLocation",
    b"_UTTypeInternetShortcut",
    b"_UTTypePNG",
    b"_UTTypeSVG",
    b"_UTTypeUTF8PlainText",
    b"_VTRegisterSupplementalVideoDecoderIfAvailable",
    b"_kVTCompressionPropertyKey_BaseLayerFrameRateFraction",
    b"_kVTCompressionPropertyKey_HDRMetadataInsertionMode",
    b"_kVTCompressionPropertyKey_OutputBitDepth",
    b"_kVTCompressionPropertyKey_ReferenceBufferCount",
    b"_kVTEncodeFrameOptionKey_BaseFrameQP",
    b"_kVTHDRMetadataInsertionMode_Auto",
    b"_kVTProfileLevel_HEVC_Main42210_AutoLevel",
    b"_kVTVideoEncoderSpecification_EnableLowLatencyRateControl",
    b"_posix_spawnattr_set_csm_np",
    b"_task_create_identity_token",
    b"_task_identity_token_get_task_port",
}

MISSING_FRAMEWORKS = {
    b"/System/Library/Frameworks/AVFAudio.framework/Versions/A/AVFAudio",
    b"/System/Library/Frameworks/Accessibility.framework/Versions/A/Accessibility",
    b"/System/Library/Frameworks/LocalAuthenticationEmbeddedUI.framework/Versions/A/LocalAuthenticationEmbeddedUI",
    b"/System/Library/Frameworks/UniformTypeIdentifiers.framework/Versions/A/UniformTypeIdentifiers",
}

def uleb128(val):
    out = bytearray()
    while True:
        b = val & 0x7F
        val >>= 7
        if val != 0:
            out.append(b | 0x80)
        else:
            out.append(b)
            break
    return bytes(out)

def sleb128(val):
    out = bytearray()
    more = True
    while more:
        b = val & 0x7F
        val >>= 7
        if (val == 0 and (b & 0x40) == 0) or (val == -1 and (b & 0x40) != 0):
            more = False
        else:
            b |= 0x80
        out.append(b)
    return bytes(out)

def encode_rebase(rebases):
    # rebases: list of (seg_idx, seg_off)
    if not rebases:
        return b""
    rebases.sort()
    out = bytearray()
    out.append(0x10 | 1) # REBASE_OPCODE_SET_TYPE_IMM(1 = POINTER)
    cur_seg = -1
    cur_off = -1
    for seg_idx, seg_off in rebases:
        if seg_idx != cur_seg or seg_off != cur_off:
            out.append(0x20 | seg_idx) # REBASE_OPCODE_SET_SEGMENT_AND_OFFSET_ULEB
            out.extend(uleb128(seg_off))
            cur_seg = seg_idx
            cur_off = seg_off
        out.append(0x50 | 1) # REBASE_OPCODE_DO_REBASE_IMM_TIMES(1)
        cur_off += 8
    out.append(0x00) # REBASE_OPCODE_DONE
    return bytes(out)

def encode_bind(binds, is_weak=False):
    # binds: list of (lib_ord, sym_bytes, addend, seg_idx, seg_off, weak_flag)
    if not binds:
        return b""
    binds.sort(key=lambda x: (x[0], x[1], x[2], x[3], x[4]))
    out = bytearray()
    out.append(0x50 | 1) # BIND_OPCODE_SET_TYPE_IMM(1 = POINTER)
    cur_lib = None
    cur_sym = None
    cur_add = 0
    cur_seg = -1
    cur_off = -1
    for lib_ord, sym, addend, seg_idx, seg_off, weak_flag in binds:
        if not is_weak and lib_ord != cur_lib:
            if lib_ord < 0:
                out.append(0x30 | (lib_ord & 0x0F)) # BIND_OPCODE_SET_DYLIB_SPECIAL_IMM
            elif lib_ord <= 15:
                out.append(0x10 | lib_ord) # BIND_OPCODE_SET_DYLIB_ORDINAL_IMM
            else:
                out.append(0x20) # BIND_OPCODE_SET_DYLIB_ORDINAL_ULEB
                out.extend(uleb128(lib_ord))
            cur_lib = lib_ord
        if sym != cur_sym:
            flags = 0x01 if (weak_flag and not is_weak) else 0x00
            out.append(0x40 | flags) # BIND_OPCODE_SET_SYMBOL_TRAILING_FLAGS_IMM
            out.extend(sym + b"\x00")
            cur_sym = sym
        if addend != cur_add:
            out.append(0x60) # BIND_OPCODE_SET_ADDEND_SLEB
            out.extend(sleb128(addend))
            cur_add = addend
        if seg_idx != cur_seg or seg_off != cur_off:
            out.append(0x70 | seg_idx) # BIND_OPCODE_SET_SEGMENT_AND_OFFSET_ULEB
            out.extend(uleb128(seg_off))
            cur_seg = seg_idx
            cur_off = seg_off
        out.append(0x90) # BIND_OPCODE_DO_BIND
        cur_off += 8
    out.append(0x00) # BIND_OPCODE_DONE
    return bytes(out)

def get_shim_path_for(binary_path):
    rel = os.path.relpath(binary_path, APP)
    if rel.endswith("Google Chrome Framework"):
        return "@loader_path/Libraries/" + SHIM_NAME
    elif "/Libraries/" in rel:
        return "@loader_path/" + SHIM_NAME
    elif "/Helpers/" in rel and ".app/" not in rel.split("/Helpers/", 1)[1]:
        return "@executable_path/../Libraries/" + SHIM_NAME
    elif "/Helpers/" in rel:
        return "@executable_path/../../../../Libraries/" + SHIM_NAME
    elif "/Contents/Library/LaunchServices/" in "/" + rel:
        return "@executable_path/../../Frameworks/Google Chrome Framework.framework/Versions/" + VER + "/Libraries/" + SHIM_NAME
    else:
        return "@executable_path/../Frameworks/Google Chrome Framework.framework/Versions/" + VER + "/Libraries/" + SHIM_NAME

def patch_binary(path):
    # 1. Thin to x86_64 if fat
    with open(path, "rb") as f:
        magic, = struct.unpack("<I", f.read(4))
    if magic == 0xBEBAFECA:
        subprocess.run(["lipo", "-thin", "x86_64", path, "-output", path], check=True)
    # Remove code signature first
    subprocess.run(["codesign", "--remove-signature", path], stderr=subprocess.DEVNULL)

    with open(path, "rb") as f:
        data = bytearray(f.read())

    magic, cputype, cpusub, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from("<IIIIIIII", data, 0)
    assert magic == 0xFEEDFACF, f"Not 64-bit Mach-O: {path}"

    # Parse load commands
    cmds = []
    pos = 32
    segments = []
    text_vmaddr = 0
    linkedit_idx = -1
    dylib_names = []
    chained_fixups_cmd = None
    exports_trie_cmd = None
    min_sec_off = 999999999

    for i in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, pos)
        raw = bytearray(data[pos:pos+cmdsize])
        cmds.append([cmd, cmdsize, raw, pos])
        if cmd == 0x19: # LC_SEGMENT_64
            segname = raw[8:24].split(b"\x00")[0]
            vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<QQQQ", raw, 24)
            nsects, = struct.unpack_from("<I", raw, 64)
            segments.append((i, segname, vmaddr, vmsize, fileoff, filesize))
            if segname == b"__TEXT":
                text_vmaddr = vmaddr
            if segname == b"__LINKEDIT":
                linkedit_idx = len(cmds) - 1
            spos = 72
            for _ in range(nsects):
                soff, = struct.unpack_from("<I", raw, spos+48)
                if 0 < soff < min_sec_off:
                    min_sec_off = soff
                spos += 80
        elif cmd in (0x0C, 0x18, 0x1F, 0x8000001E): # LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB, LC_REEXPORT_DYLIB, LC_LOAD_UPWARD_DYLIB
            name_off, = struct.unpack_from("<I", raw, 8)
            name = bytes(raw[name_off:].split(b"\x00")[0])
            dylib_names.append((len(cmds)-1, name))
        elif cmd == 0x80000034: # LC_DYLD_CHAINED_FIXUPS
            chained_fixups_cmd = struct.unpack_from("<IIII", raw, 0) # cmd, size, dataoff, datasize
        elif cmd == 0x80000033: # LC_DYLD_EXPORTS_TRIE
            exports_trie_cmd = struct.unpack_from("<IIII", raw, 0)
        elif cmd == 0x32: # LC_BUILD_VERSION
            # platform, minos, sdk, ntools
            plat, minos, sdk, ntools = struct.unpack_from("<IIII", raw, 8)
            if plat == 1 and minos > 0x000A0F00:
                struct.pack_into("<I", raw, 12, 0x000A0F00) # 10.15.0
        pos += cmdsize

    shim_path = get_shim_path_for(path).encode()
    shim_ordinal = None

    # Check if we need shim
    # Replace any missing framework dylibs with shim_path
    for cmd_idx, dname in dylib_names:
        if dname in MISSING_FRAMEWORKS:
            raw = cmds[cmd_idx][2]
            name_off, = struct.unpack_from("<I", raw, 8)
            new_len = (name_off + len(shim_path) + 1 + 7) & ~7
            new_raw = bytearray(new_len)
            new_raw[:name_off] = raw[:name_off]
            struct.pack_into("<II", new_raw, 0, 0x0C, new_len)
            new_raw[name_off:name_off+len(shim_path)] = shim_path
            cmds[cmd_idx][1] = new_len
            cmds[cmd_idx][2] = new_raw
            if shim_ordinal is None:
                shim_ordinal = dylib_names.index((cmd_idx, dname)) + 1

    # Check if binary has any MISSING_SYMBOLS in chained fixups and doesn't have shim yet
    if chained_fixups_cmd:
        _, _, cf_off, cf_size = chained_fixups_cmd
        fix_ver, starts_off, imports_off, syms_off, imp_cnt, imp_fmt, sym_fmt = struct.unpack_from("<IIIIIII", data, cf_off)
        needs_shim = False
        imports = []
        for idx in range(imp_cnt):
            if imp_fmt == 1:
                v, = struct.unpack_from("<I", data, cf_off + imports_off + idx*4)
                lib_ord = v & 0xFF
                if lib_ord >= 128: lib_ord -= 256
                weak = (v >> 8) & 1
                name_off = (v >> 9) & 0x7FFFFF
                addend = 0
            elif imp_fmt == 2:
                v, addend = struct.unpack_from("<Ii", data, cf_off + imports_off + idx*8)
                lib_ord = v & 0xFF
                if lib_ord >= 128: lib_ord -= 256
                weak = (v >> 8) & 1
                name_off = (v >> 9) & 0x7FFFFF
            elif imp_fmt == 3:
                v, addend = struct.unpack_from("<Qq", data, cf_off + imports_off + idx*16)
                lib_ord = v & 0xFF
                if lib_ord >= 128: lib_ord -= 256
                weak = (v >> 8) & 1
                name_off = (v >> 32) & 0xFFFFFFFF
            else:
                raise ValueError(f"Unknown imp_fmt {imp_fmt}")
            s_start = cf_off + syms_off + name_off
            s_end = data.index(b"\x00", s_start)
            sym_name = bytes(data[s_start:s_end])
            if sym_name in MISSING_SYMBOLS and not weak:
                needs_shim = True
            imports.append((lib_ord, weak, sym_name, addend))

        # If needs_shim and shim_ordinal is None, replace ApplicationServices if present, else add LC_LOAD_DYLIB
        add_shim_cmd = None
        if needs_shim and shim_ordinal is None:
            replaced_as = False
            for cmd_idx, dname in dylib_names:
                if dname == b"/System/Library/Frameworks/ApplicationServices.framework/Versions/A/ApplicationServices":
                    raw = cmds[cmd_idx][2]
                    name_off, = struct.unpack_from("<I", raw, 8)
                    new_len = (name_off + len(shim_path) + 1 + 7) & ~7
                    new_raw = bytearray(new_len)
                    new_raw[:name_off] = raw[:name_off]
                    struct.pack_into("<II", new_raw, 0, 0x0C, new_len)
                    new_raw[name_off:name_off+len(shim_path)] = shim_path
                    cmds[cmd_idx][1] = new_len
                    cmds[cmd_idx][2] = new_raw
                    shim_ordinal = dylib_names.index((cmd_idx, dname)) + 1
                    replaced_as = True
                    break
            if not replaced_as:
                shim_ordinal = len(dylib_names) + 1
                slen = 24 + len(shim_path) + 1
                slen_aligned = (slen + 7) & ~7
                add_shim_cmd = bytearray(slen_aligned)
                struct.pack_into("<IIIIII", add_shim_cmd, 0, 0x0C, slen_aligned, 24, 0, 0x10000, 0x10000)
                add_shim_cmd[24:24+len(shim_path)] = shim_path

        # Walk starts
        rebases = []
        binds = []
        weak_binds = []
        seg_cnt, = struct.unpack_from("<I", data, cf_off + starts_off)
        for s_idx in range(seg_cnt):
            s_info_off, = struct.unpack_from("<I", data, cf_off + starts_off + 4 + s_idx*4)
            if s_info_off == 0:
                continue
            seg_base = cf_off + starts_off + s_info_off
            sz, page_size, ptr_fmt, seg_off_base, max_valid, page_cnt = struct.unpack_from("<IHHQIH", data, seg_base)
            # Find matching segment fileoff
            _, _, seg_vmaddr, _, seg_fileoff, _ = segments[s_idx]
            for p_idx in range(page_cnt):
                p_start, = struct.unpack_from("<H", data, seg_base + 22 + p_idx*2)
                if p_start == 0xFFFF:
                    continue
                cur_in_seg = p_idx * page_size + p_start
                while True:
                    file_pos = seg_fileoff + cur_in_seg
                    val, = struct.unpack_from("<Q", data, file_pos)
                    is_bind = (val >> 63) & 1
                    nxt = (val >> 51) & 0xFFF
                    if is_bind:
                        ord_idx = val & 0xFFFFFF
                        add8 = (val >> 24) & 0xFF
                        lib_ord, weak, sym_name, imp_add = imports[ord_idx]
                        total_add = imp_add + add8
                        # Redirect missing symbol to shim
                        if sym_name in MISSING_SYMBOLS and shim_ordinal is not None:
                            lib_ord = shim_ordinal
                            weak = 0
                        if weak and lib_ord <= 0:
                            weak_binds.append((lib_ord, sym_name, total_add, s_idx, cur_in_seg, weak))
                        elif weak:
                            # strong/weak bind with lib_ord > 0 goes into regular bind with weak flag
                            binds.append((lib_ord, sym_name, total_add, s_idx, cur_in_seg, 1))
                        else:
                            binds.append((lib_ord, sym_name, total_add, s_idx, cur_in_seg, 0))
                        struct.pack_into("<Q", data, file_pos, 0)
                    else:
                        target = val & 0xFFFFFFFFF
                        high8 = (val >> 36) & 0xFF
                        if ptr_fmt == 6: # DYLD_CHAINED_PTR_64_OFFSET
                            unslid = text_vmaddr + target + (high8 << 56)
                        elif ptr_fmt == 2: # DYLD_CHAINED_PTR_64
                            unslid = target + (high8 << 56)
                        else:
                            raise ValueError(f"Unsupported ptr_fmt {ptr_fmt}")
                        struct.pack_into("<Q", data, file_pos, unslid)
                        rebases.append((s_idx, cur_in_seg))
                    if nxt == 0:
                        break
                    cur_in_seg += nxt * 4

        rebase_bytes = encode_rebase(rebases)
        bind_bytes = encode_bind(binds, is_weak=False)
        weak_bind_bytes = encode_bind(weak_binds, is_weak=True)

        # Pad to 8-byte alignment
        def pad8(b):
            rem = len(b) % 8
            return b + (b"\x00" * (8 - rem) if rem else b"")
        rebase_bytes = pad8(rebase_bytes)
        bind_bytes = pad8(bind_bytes)
        weak_bind_bytes = pad8(weak_bind_bytes)

        # Append to end of file (which is end of __LINKEDIT)
        # Ensure current file length is 8-byte aligned
        if len(data) % 8 != 0:
            data.extend(b"\x00" * (8 - (len(data) % 8)))

        rebase_off = len(data) if rebase_bytes else 0
        data.extend(rebase_bytes)
        bind_off = len(data) if bind_bytes else 0
        data.extend(bind_bytes)
        weak_bind_off = len(data) if weak_bind_bytes else 0
        data.extend(weak_bind_bytes)

        export_size = exports_trie_cmd[3] if exports_trie_cmd else 0
        if export_size > 0:
            exp_bytes = bytes(data[exports_trie_cmd[2]:exports_trie_cmd[2] + export_size])
            export_off = len(data)
            data.extend(pad8(exp_bytes))
        else:
            export_off = 0

        # Update __LINKEDIT vmsize (offset 32) and filesize (offset 48)
        le_raw = cmds[linkedit_idx][2]
        _, _, le_vmaddr, le_vmsize, le_fileoff, le_filesize = segments[linkedit_idx]
        new_le_filesize = len(data) - le_fileoff
        new_le_vmsize = (new_le_filesize + 0xFFF) & ~0xFFF
        struct.pack_into("<Q", le_raw, 32, new_le_vmsize)
        struct.pack_into("<Q", le_raw, 48, new_le_filesize)

        # Build LC_DYLD_INFO_ONLY (cmd 0x80000022, size 48)
        dyld_info_cmd = struct.pack("<IIIIIIIIIIII",
            0x80000022, 48,
            rebase_off, len(rebase_bytes),
            bind_off, len(bind_bytes),
            weak_bind_off, len(weak_bind_bytes),
            0, 0, # lazy_bind
            export_off, export_size
        )

        # Rebuild load commands list
        new_cmds_bytes = bytearray()
        new_ncmds = 0
        for cmd, cmdsize, raw, _ in cmds:
            if cmd in (0x80000034, 0x80000033): # drop chained_fixups and exports_trie
                continue
            new_cmds_bytes.extend(raw)
            new_ncmds += 1
        new_cmds_bytes.extend(dyld_info_cmd)
        new_ncmds += 1
        if add_shim_cmd:
            new_cmds_bytes.extend(add_shim_cmd)
            new_ncmds += 1

        assert 32 + len(new_cmds_bytes) <= min_sec_off, f"Header overflow in {path}: {32+len(new_cmds_bytes)} > {min_sec_off}"
        # Zero old header area and write new load commands
        data[32:min_sec_off] = b"\x00" * (min_sec_off - 32)
        data[32:32+len(new_cmds_bytes)] = new_cmds_bytes
        struct.pack_into("<II", data, 16, new_ncmds, len(new_cmds_bytes))
    else:
        # No chained fixups, just write back updated load commands (e.g. minos)
        for cmd, cmdsize, raw, orig_pos in cmds:
            data[orig_pos:orig_pos+cmdsize] = raw

    with open(path, "wb") as f:
        f.write(data)
    print(f"Patched: {os.path.relpath(path, APP)}")

# Find all Mach-O files and patch them
macho_files = []
for root, dirs, files in os.walk(APP):
    for f in files:
        p = os.path.join(root, f)
        if os.path.islink(p) or f == SHIM_NAME:
            continue
        if "GoogleUpdater.app" in p or "LaunchServices" in p:
            continue
        if os.access(p, os.X_OK) or f.endswith(".dylib") or f.endswith(".so"):
            out = subprocess.check_output(["file", p], text=True)
            if "Mach-O" in out:
                macho_files.append(p)

for mf in macho_files:
    patch_binary(mf)

print("Done patching all Mach-O binaries!")
