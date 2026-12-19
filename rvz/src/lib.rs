use nod::read::{DiscOptions, DiscReader};
use std::ffi::{CStr, c_char};
use std::fs::{self, OpenOptions};
use std::io::{self, Read, Seek, SeekFrom};
use std::os::unix::ffi::OsStrExt;
use std::path::Path;

const MAX_GAMECUBE_DISC_SIZE: u64 = 1_459_978_240;

fn convert(source: &Path, destination: &Path) -> Result<(), String> {
    let mut magic = [0; 4];
    fs::File::open(source).and_then(|mut f| f.read_exact(&mut magic))
        .map_err(|e| format!("Cannot read RVZ image: {e}"))?;
    if magic != *b"RVZ\x01" {
        return Err("This file is not an RVZ image.".into());
    }
    let mut disc = DiscReader::new(source, &DiscOptions::default())
        .map_err(|e| format!("Cannot open RVZ image: {e}"))?;
    let header = disc.header();
    if header.game_id != *b"GMSE01" || header.disc_num != 0 || header.disc_version != 0
        || header.gcn_magic != [0xc2, 0x33, 0x9f, 0x3d] {
        return Err("This build requires North American Sunshine GMSE01, disc 1, revision 0.".into());
    }
    let size = disc.disc_size();
    if !(0x440..=MAX_GAMECUBE_DISC_SIZE).contains(&size) {
        return Err("The RVZ disc size is invalid.".into());
    }
    disc.seek(SeekFrom::Start(0)).map_err(|e| format!("Cannot read RVZ image: {e}"))?;
    let mut output = OpenOptions::new().write(true).create_new(true).open(destination)
        .map_err(|e| format!("Cannot create the imported image: {e}"))?;
    let result = io::copy(&mut disc.take(size), &mut output)
        .and_then(|copied| if copied == size { Ok(()) } else { Err(io::ErrorKind::UnexpectedEof.into()) })
        .map_err(|e| format!("Cannot convert RVZ image: {e}"));
    drop(output);
    if result.is_err() { let _ = fs::remove_file(destination); }
    result
}

/// Converts to a new staging file. The caller owns validation and installation.
///
/// # Safety
/// Paths must be valid NUL-terminated strings, and `error` must point to a writable
/// buffer of `error_len` bytes. Paths and the output buffer must not overlap.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn sms_convert_rvz(
    source: *const c_char, destination: *const c_char, error: *mut c_char, error_len: usize,
) -> bool {
    if source.is_null() || destination.is_null() || error.is_null() || error_len == 0 { return false; }
    let result = std::panic::catch_unwind(|| {
        // SAFETY: Guaranteed by the caller for the duration of this function.
        let source = unsafe { CStr::from_ptr(source) };
        let destination = unsafe { CStr::from_ptr(destination) };
        let source = Path::new(std::ffi::OsStr::from_bytes(source.to_bytes()));
        let destination = Path::new(std::ffi::OsStr::from_bytes(destination.to_bytes()));
        convert(source, destination)
    }).unwrap_or_else(|_| Err("Could not decode this RVZ image.".into()));
    match result {
        Ok(()) => true,
        Err(message) => {
            let bytes = message.as_bytes();
            let len = bytes.len().min(error_len - 1);
            // SAFETY: Guaranteed writable buffer; the copy is limited to its capacity.
            unsafe { std::ptr::copy_nonoverlapping(bytes.as_ptr(), error.cast::<u8>(), len); *error.add(len) = 0; }
            false
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use nod::common::{Compression, Format};
    use nod::write::{DiscWriter, FormatOptions, ProcessOptions};
    use std::io::Write;
    use std::sync::atomic::{AtomicU64, Ordering};
    use std::time::{SystemTime, UNIX_EPOCH};

    struct Fixture(std::path::PathBuf);
    impl Fixture {
        fn new() -> Self {
            static NEXT_ID: AtomicU64 = AtomicU64::new(0);
            let id = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
            let sequence = NEXT_ID.fetch_add(1, Ordering::Relaxed);
            let path = std::env::temp_dir().join(format!("sunshine-rvz-{}-{id}-{sequence}", std::process::id()));
            fs::create_dir(&path).unwrap();
            Self(path)
        }
        fn path(&self, name: &str) -> std::path::PathBuf { self.0.join(name) }
    }
    impl Drop for Fixture { fn drop(&mut self) { let _ = fs::remove_dir_all(&self.0); } }

    fn fixture_rvz(fixture: &Fixture, id: &[u8; 6], compression: Compression) -> Vec<u8> {
        let mut iso = vec![0u8; 0x400000];
        iso[..6].copy_from_slice(id);
        iso[0x1c..0x20].copy_from_slice(&[0xc2, 0x33, 0x9f, 0x3d]);
        iso[0x420..0x424].copy_from_slice(&0x1000u32.to_be_bytes());
        iso[0x424..0x428].copy_from_slice(&0x2000u32.to_be_bytes());
        iso[0x428..0x42c].copy_from_slice(&12u32.to_be_bytes());
        iso[0x2000] = 1;
        iso[0x2008..0x200c].copy_from_slice(&1u32.to_be_bytes());
        iso[0x8000..0x8004].copy_from_slice(b"test");
        let source = fixture.path("source.iso");
        fs::write(&source, &iso).unwrap();
        let disc = DiscReader::new(&source, &DiscOptions::default()).unwrap();
        let options = FormatOptions { format: Format::Rvz, compression, block_size: 0x20000 };
        let writer = DiscWriter::new(disc, &options).unwrap();
        let mut output = fs::File::create(fixture.path("source.rvz")).unwrap();
        let finalization = writer.process(|data, _, _| output.write_all(&data), &ProcessOptions::default()).unwrap();
        output.seek(SeekFrom::Start(0)).unwrap();
        output.write_all(&finalization.header).unwrap();
        iso
    }

    #[test]
    fn converts_supported_compression_without_changing_bytes() {
        for compression in [Compression::None, Compression::Zstandard(3), Compression::Lzma(3), Compression::Lzma2(3), Compression::Bzip2(3)] {
            let fixture = Fixture::new();
            let expected = fixture_rvz(&fixture, b"GMSE01", compression);
            let output = fixture.path("converted.gcm");
            let source = std::ffi::CString::new(fixture.path("source.rvz").as_os_str().as_bytes()).unwrap();
            let destination = std::ffi::CString::new(output.as_os_str().as_bytes()).unwrap();
            let mut error = [0 as c_char; 512];
            let converted = unsafe { sms_convert_rvz(source.as_ptr(), destination.as_ptr(), error.as_mut_ptr(), error.len()) };
            assert!(converted, "{}", unsafe { CStr::from_ptr(error.as_ptr()) }.to_string_lossy());
            assert_eq!(fs::read(output).unwrap(), expected);
        }
    }

    #[test]
    fn rejects_wrong_game_and_preserves_existing_output() {
        let fixture = Fixture::new();
        fixture_rvz(&fixture, b"GMSE02", Compression::Zstandard(3));
        let output = fixture.path("existing.gcm");
        fs::write(&output, b"existing").unwrap();
        assert!(convert(&fixture.path("source.rvz"), &output).is_err());
        assert_eq!(fs::read(output).unwrap(), b"existing");
    }

    #[test]
    fn rejects_damaged_input_and_never_overwrites_existing_output() {
        let fixture = Fixture::new();
        fixture_rvz(&fixture, b"GMSE01", Compression::Zstandard(3));
        let source = fixture.path("source.rvz");
        let output = fixture.path("existing.gcm");
        fs::write(&output, b"existing").unwrap();
        assert!(convert(&source, &output).is_err());
        assert_eq!(fs::read(&output).unwrap(), b"existing");
        fs::remove_file(&output).unwrap();
        fs::write(&source, b"RVZ\x01broken").unwrap();
        assert!(convert(&source, &output).is_err());
        assert!(!output.exists());
    }

    #[test]
    fn c_api_reports_errors_and_leaves_no_staging_file() {
        let fixture = Fixture::new();
        let source = fixture.path("broken.rvz");
        let output = fixture.path("staging.gcm");
        fs::write(&source, b"RVZ\x01broken").unwrap();
        let source = std::ffi::CString::new(source.as_os_str().as_bytes()).unwrap();
        let output_c = std::ffi::CString::new(output.as_os_str().as_bytes()).unwrap();
        let mut message = [0 as c_char; 256];
        assert!(!unsafe { sms_convert_rvz(source.as_ptr(), output_c.as_ptr(), message.as_mut_ptr(), message.len()) });
        assert!(!unsafe { CStr::from_ptr(message.as_ptr()) }.to_bytes().is_empty());
        assert!(!output.exists());
    }
}
