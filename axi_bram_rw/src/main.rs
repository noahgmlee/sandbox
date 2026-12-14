mod devmem;
mod i2c;
mod spi;

use std::env;
use std::process;

fn usage() -> &'static str {
    "usage:
  axi_bram_rw devmem read  <byte_offset_hex>
  axi_bram_rw devmem read8 <byte_offset_hex>
  axi_bram_rw devmem write <aligned_offset_hex> <value_hex>
  axi_bram_rw spi read  <byte_address_hex>
  axi_bram_rw spi write <byte_address_hex> <byte_hex>
  axi_bram_rw i2c read  <byte_address_hex>
  axi_bram_rw i2c write <byte_address_hex> <byte_hex>

Legacy devmem aliases:
  axi_bram_rw read  <aligned_offset_hex>
  axi_bram_rw write <aligned_offset_hex> <value_hex>"
}

fn parse_hex(value: &str) -> Result<u64, String> {
    let digits = value
        .strip_prefix("0x")
        .or_else(|| value.strip_prefix("0X"))
        .unwrap_or(value);
    if digits.is_empty() {
        return Err(format!("invalid hex value: {value}"));
    }
    u64::from_str_radix(digits, 16).map_err(|_| format!("invalid hex value: {value}"))
}

fn parse_u32(value: &str) -> Result<u32, String> {
    u32::try_from(parse_hex(value)?).map_err(|_| format!("value does not fit in 32 bits: {value}"))
}

fn run() -> Result<(), String> {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.is_empty() {
        return Err(usage().to_string());
    }

    let (transport, operation, rest) = if args[0] == "spi" || args[0] == "i2c" || args[0] == "devmem" {
        if args.len() < 2 {
            return Err(usage().to_string());
        }
        (args[0].as_str(), args[1].as_str(), &args[2..])
    } else {
        ("devmem", args[0].as_str(), &args[1..])
    };

    match (transport, operation, rest) {
        ("devmem", "read", [offset]) => {
            let offset = parse_hex(offset)?;
            let value = devmem::read32(offset).map_err(|error| error.to_string())?;
            println!(
                "[0x{:08X}] = 0x{:08X}",
                devmem::AXI_BRAM_BASE + offset,
                value
            );
        }
        ("devmem", "read8", [offset]) => {
            let offset = parse_hex(offset)?;
            let value = devmem::read8(offset).map_err(|error| error.to_string())?;
            println!(
                "[0x{:08X}] = 0x{:02X}",
                devmem::AXI_BRAM_BASE + offset,
                value
            );
        }
        ("devmem", "write", [offset, value]) => {
            let offset = parse_hex(offset)?;
            let value = parse_u32(value)?;
            devmem::write32(offset, value).map_err(|error| error.to_string())?;
            println!(
                "wrote 0x{value:08X} to [0x{:08X}]",
                devmem::AXI_BRAM_BASE + offset
            );
        }
        ("spi", "read", [address]) => {
            let address = u16::try_from(parse_hex(address)?)
                .map_err(|_| format!("SPI address exceeds 0x{:04X}", spi::MAX_ADDRESS))?;
            let value = spi::read_byte(address).map_err(|error| error.to_string())?;
            println!("[0x{address:04X}] = 0x{value:02X} (SPI)");
        }
        ("spi", "write", [address, value]) => {
            let address = u16::try_from(parse_hex(address)?)
                .map_err(|_| format!("SPI address exceeds 0x{:04X}", spi::MAX_ADDRESS))?;
            let value = u8::try_from(parse_hex(value)?)
                .map_err(|_| format!("byte value does not fit in 8 bits: {value}"))?;
            spi::write_byte(address, value).map_err(|error| error.to_string())?;
            println!("wrote 0x{value:02X} to byte address 0x{address:04X} (SPI)");
        }
        ("i2c", "read", [address]) => {
            let address = u16::try_from(parse_hex(address)?)
                .map_err(|_| format!("I2C address exceeds 0x{:04X}", i2c::MAX_ADDRESS))?;
            let value = i2c::read_byte(address).map_err(|error| error.to_string())?;
            println!("[0x{address:04X}] = 0x{value:02X} (I2C)");
        }
        ("i2c", "write", [address, value]) => {
            let address = u16::try_from(parse_hex(address)?)
                .map_err(|_| format!("I2C address exceeds 0x{:04X}", i2c::MAX_ADDRESS))?;
            let value = u8::try_from(parse_hex(value)?)
                .map_err(|_| format!("byte value does not fit in 8 bits: {value}"))?;
            i2c::write_byte(address, value).map_err(|error| error.to_string())?;
            println!("wrote 0x{value:02X} to byte address 0x{address:04X} (I2C)");
        }
        _ => return Err(usage().to_string()),
    }

    Ok(())
}

fn main() {
    if let Err(error) = run() {
        eprintln!("{error}");
        process::exit(2);
    }
}

#[cfg(test)]
mod tests {
    use super::parse_hex;

    #[test]
    fn parses_hex_with_or_without_prefix() {
        assert_eq!(parse_hex("0xA05").unwrap(), 0xA05);
        assert_eq!(parse_hex("a05").unwrap(), 0xA05);
    }

    #[test]
    fn rejects_empty_or_invalid_hex() {
        assert!(parse_hex("0x").is_err());
        assert!(parse_hex("xyz").is_err());
    }
}
