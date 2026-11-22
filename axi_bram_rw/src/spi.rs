use std::fs::OpenOptions;
use std::io;
use std::os::fd::AsRawFd;
use std::thread;
use std::time::Duration;

pub const MAX_ADDRESS: u16 = 0x7FFF;
const DEVICE: &str = "/dev/spidev2.1";
const SPEED_HZ: u32 = 10_000_000;
const READ_TURNAROUND: Duration = Duration::from_millis(1);

#[repr(C)]
struct SpiIocTransfer {
    tx_buf: u64,
    rx_buf: u64,
    len: u32,
    speed_hz: u32,
    delay_usecs: u16,
    bits_per_word: u8,
    cs_change: u8,
    tx_nbits: u8,
    rx_nbits: u8,
    word_delay_usecs: u8,
    pad: u8,
}

const fn ioc(direction: u64, kind: u8, number: u8, size: usize) -> libc::c_ulong {
    ((direction << 30) | ((size as u64) << 16) | ((kind as u64) << 8) | number as u64)
        as libc::c_ulong
}

const SPI_IOC_WR_MODE: libc::c_ulong = ioc(1, b'k', 1, std::mem::size_of::<u8>());
const SPI_IOC_MESSAGE_1: libc::c_ulong = ioc(1, b'k', 0, std::mem::size_of::<SpiIocTransfer>());

struct SpiDevice {
    file: std::fs::File,
}

impl SpiDevice {
    fn open() -> io::Result<Self> {
        let file = OpenOptions::new().read(true).write(true).open(DEVICE)?;
        Ok(Self { file })
    }

    fn set_mode_zero(&self) -> io::Result<()> {
        let mode = 0u8;
        let result =
            unsafe { libc::ioctl(self.file.as_raw_fd(), SPI_IOC_WR_MODE, &mode as *const u8) };
        if result < 0 {
            return Err(io::Error::last_os_error());
        }
        Ok(())
    }

    fn transfer(&self, tx: &[u8]) -> io::Result<Vec<u8>> {
        self.set_mode_zero()?;
        let mut rx = vec![0u8; tx.len()];
        let transfer = SpiIocTransfer {
            tx_buf: tx.as_ptr() as usize as u64,
            rx_buf: rx.as_mut_ptr() as usize as u64,
            len: u32::try_from(tx.len()).map_err(|_| {
                io::Error::new(io::ErrorKind::InvalidInput, "SPI transfer is too long")
            })?,
            speed_hz: SPEED_HZ,
            delay_usecs: 0,
            bits_per_word: 8,
            cs_change: 0,
            tx_nbits: 0,
            rx_nbits: 0,
            word_delay_usecs: 0,
            pad: 0,
        };

        let result = unsafe {
            libc::ioctl(
                self.file.as_raw_fd(),
                SPI_IOC_MESSAGE_1,
                &transfer as *const SpiIocTransfer,
            )
        };
        if result < 0 {
            return Err(io::Error::last_os_error());
        }
        Ok(rx)
    }
}

fn command_header(address: u16, write: bool) -> io::Result<[u8; 2]> {
    if address > MAX_ADDRESS {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            format!("SPI address exceeds 0x{MAX_ADDRESS:04X}"),
        ));
    }
    let header = (address & MAX_ADDRESS) | (u16::from(write) << 15);
    Ok([(header >> 8) as u8, header as u8])
}

pub fn read_byte(address: u16) -> io::Result<u8> {
    let device = SpiDevice::open()?;
    let header = command_header(address, false)?;
    device.transfer(&header)?;

    thread::sleep(READ_TURNAROUND);
    let response = device.transfer(&[0x00])?;
    Ok(response[0])
}

pub fn write_byte(address: u16, value: u8) -> io::Result<()> {
    let device = SpiDevice::open()?;
    let header = command_header(address, true)?;
    device.transfer(&[header[0], header[1], value])?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{command_header, MAX_ADDRESS};

    #[test]
    fn read_header_is_msb_first_with_read_bit_clear() {
        assert_eq!(command_header(0x1234, false).unwrap(), [0x12, 0x34]);
    }

    #[test]
    fn write_header_sets_the_first_wire_bit() {
        assert_eq!(command_header(0x1234, true).unwrap(), [0x92, 0x34]);
    }

    #[test]
    fn rejects_addresses_outside_the_15_bit_protocol() {
        assert!(command_header(MAX_ADDRESS + 1, false).is_err());
    }
}
