//! Raw /dev/mem read/write tool for the AXI BRAM at 0xA000_0000 on the KR260.
//!
//! The BRAM controller's AXI slave port is configured with a 128-bit data
//! width, but that only describes the bus width between the AXI interconnect
//! and the controller/BRAM. The PS's AXI interconnect (Vivado auto-inserted
//! SmartConnect/width-converter) handles narrowing that down to whatever
//! width the bus master (us, via mmap) issues, so plain 32-bit loads/stores
//! work fine here - no need to assemble 128-bit transactions in software.
//!
//! Usage:
//!   axi_bram_rw read  <offset_hex>
//!   axi_bram_rw write <offset_hex> <value_hex>
//!
//! Requires root (or CAP_SYS_RAWIO) to open /dev/mem, and the kernel must not
//! have CONFIG_STRICT_DEVMEM restricting this physical range.

use std::env;
use std::fs::OpenOptions;
use std::os::unix::io::AsRawFd;
use std::process::exit;
use std::ptr;

const AXI_BRAM_BASE: u64 = 0xA000_0000;
const MAP_SIZE: usize = 0x1000; // one page; bump if your BRAM is bigger than 4KB

struct MappedMem {
    base: *mut u8,
}

impl MappedMem {
    fn open(phys_addr: u64) -> MappedMem {
        let page_mask = 0xFFF;
        let page_base = phys_addr & !page_mask;
        let page_offset = (phys_addr & page_mask) as usize;

        let mem = OpenOptions::new()
            .read(true)
            .write(true)
            .open("/dev/mem")
            .unwrap_or_else(|e| {
                eprintln!("failed to open /dev/mem: {e} (are you root?)");
                exit(1);
            });

        let map = unsafe {
            libc::mmap(
                ptr::null_mut(),
                MAP_SIZE,
                libc::PROT_READ | libc::PROT_WRITE,
                libc::MAP_SHARED,
                mem.as_raw_fd(),
                page_base as libc::off_t,
            )
        };

        if map == libc::MAP_FAILED {
            eprintln!("mmap failed (errno {})", std::io::Error::last_os_error());
            exit(1);
        }

        MappedMem {
            base: unsafe { (map as *mut u8).add(page_offset) },
        }
    }

    unsafe fn read32(&self, offset: usize) -> u32 {
        let ptr = self.base.add(offset) as *mut u32;
        ptr.read_volatile()
    }

    unsafe fn write32(&self, offset: usize, val: u32) {
        let ptr = self.base.add(offset) as *mut u32;
        ptr.write_volatile(val);
    }
}

impl Drop for MappedMem {
    fn drop(&mut self) {
        // base was offset within the page; unmap using the page-aligned pointer/size.
        let page_base = ((self.base as usize) & !0xFFF) as *mut libc::c_void;
        unsafe {
            libc::munmap(page_base, MAP_SIZE);
        }
    }
}

fn parse_hex(s: &str) -> u64 {
    let s = s.trim_start_matches("0x").trim_start_matches("0X");
    u64::from_str_radix(s, 16).unwrap_or_else(|_| {
        eprintln!("invalid hex value: {s}");
        exit(1);
    })
}

fn usage() -> ! {
    eprintln!("usage:");
    eprintln!("  axi_bram_rw read  <offset_hex>");
    eprintln!("  axi_bram_rw write <offset_hex> <value_hex>");
    exit(1);
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 3 {
        usage();
    }

    let offset = parse_hex(&args[2]) as usize;
    let mem = MappedMem::open(AXI_BRAM_BASE);

    match args[1].as_str() {
        "read" => {
            let val = unsafe { mem.read32(offset) };
            println!("[0x{:08X}] = 0x{:08X}", AXI_BRAM_BASE as usize + offset, val);
        }
        "write" => {
            if args.len() < 4 {
                usage();
            }
            let val = parse_hex(&args[3]) as u32;
            unsafe { mem.write32(offset, val) };
            println!("wrote 0x{:08X} to [0x{:08X}]", val, AXI_BRAM_BASE as usize + offset);
        }
        _ => usage(),
    }
}
