use std::fs::OpenOptions;
use std::io;
use std::os::fd::AsRawFd;
use std::ptr;

pub const AXI_BRAM_BASE: u64 = 0xA000_0000;
const MAP_SIZE: usize = 0x4000;

struct MappedMem {
    base: *mut u8,
}

impl MappedMem {
    fn open() -> io::Result<Self> {
        let file = OpenOptions::new().read(true).write(true).open("/dev/mem")?;

        let mapping = unsafe {
            libc::mmap(
                ptr::null_mut(),
                MAP_SIZE,
                libc::PROT_READ | libc::PROT_WRITE,
                libc::MAP_SHARED,
                file.as_raw_fd(),
                AXI_BRAM_BASE as libc::off_t,
            )
        };

        if mapping == libc::MAP_FAILED {
            return Err(io::Error::last_os_error());
        }

        Ok(Self {
            base: mapping.cast(),
        })
    }

    fn check_range(offset: u64, width: usize) -> io::Result<usize> {
        let offset = usize::try_from(offset)
            .map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "offset is too large"))?;
        if offset > MAP_SIZE || width > MAP_SIZE - offset {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                format!("offset is outside the mapped BRAM range (0..0x{MAP_SIZE:X})"),
            ));
        }
        Ok(offset)
    }

    fn read32(&self, offset: u64) -> io::Result<u32> {
        if offset & 0x3 != 0 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "32-bit reads require a 4-byte-aligned offset",
            ));
        }
        let offset = Self::check_range(offset, std::mem::size_of::<u32>())?;
        Ok(unsafe { ptr::read_volatile(self.base.add(offset).cast::<u32>()) })
    }

    fn write32(&self, offset: u64, value: u32) -> io::Result<()> {
        if offset & 0x3 != 0 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "32-bit writes require a 4-byte-aligned offset",
            ));
        }
        let offset = Self::check_range(offset, std::mem::size_of::<u32>())?;
        unsafe {
            ptr::write_volatile(self.base.add(offset).cast::<u32>(), value);
        }
        Ok(())
    }
}

impl Drop for MappedMem {
    fn drop(&mut self) {
        unsafe {
            libc::munmap(self.base.cast(), MAP_SIZE);
        }
    }
}

pub fn read32(offset: u64) -> io::Result<u32> {
    MappedMem::open()?.read32(offset)
}

pub fn read8(byte_offset: u64) -> io::Result<u8> {
    let aligned_offset = byte_offset & !0x3;
    let lane = (byte_offset & 0x3) * 8;
    Ok((MappedMem::open()?.read32(aligned_offset)? >> lane) as u8)
}

pub fn write32(offset: u64, value: u32) -> io::Result<()> {
    MappedMem::open()?.write32(offset, value)
}
