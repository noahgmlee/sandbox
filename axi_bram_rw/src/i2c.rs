use std::fs::{self, File, OpenOptions};
use std::io::{self, Read, Write};
use std::os::fd::AsRawFd;

pub const MAX_ADDRESS: u16 = 0x7FFF;
const CONTROLLER: &str = "/sys/bus/platform/devices/ff020000.i2c";
const SLAVE_ADDRESS: libc::c_ulong = 0x50;
const I2C_SLAVE: libc::c_ulong = 0x0703;

fn bus_device() -> io::Result<String> {
    for entry in fs::read_dir(CONTROLLER)? {
        let name = entry?.file_name().into_string().unwrap_or_default();
        if name.starts_with("i2c-") {
            return Ok(format!("/dev/{name}"));
        }
    }
    Err(io::Error::new(
        io::ErrorKind::NotFound,
        format!("no I2C bus under {CONTROLLER}"),
    ))
}

fn open() -> io::Result<File> {
    let file = OpenOptions::new().read(true).write(true).open(bus_device()?)?;
    let result = unsafe { libc::ioctl(file.as_raw_fd(), I2C_SLAVE, SLAVE_ADDRESS) };
    if result < 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(file)
}

fn command_header(address: u16, write: bool) -> io::Result<[u8; 2]> {
    if address > MAX_ADDRESS {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            format!("I2C address exceeds 0x{MAX_ADDRESS:04X}"),
        ));
    }
    let header = address | (u16::from(write) << 15);
    Ok([(header >> 8) as u8, header as u8])
}

pub fn read_byte(address: u16) -> io::Result<u8> {
    let mut device = open()?;
    device.write_all(&command_header(address, false)?)?;
    let mut value = [0u8; 1];
    device.read_exact(&mut value)?;
    Ok(value[0])
}

pub fn write_byte(address: u16, value: u8) -> io::Result<()> {
    let mut device = open()?;
    let header = command_header(address, true)?;
    device.write_all(&[header[0], header[1], value])?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{command_header, MAX_ADDRESS};

    #[test]
    fn read_header_has_the_write_bit_clear() {
        assert_eq!(command_header(0x1234, false).unwrap(), [0x12, 0x34]);
    }

    #[test]
    fn write_header_sets_the_top_bit() {
        assert_eq!(command_header(0x1234, true).unwrap(), [0x92, 0x34]);
    }

    #[test]
    fn rejects_addresses_outside_15_bits() {
        assert!(command_header(MAX_ADDRESS + 1, false).is_err());
    }
}
