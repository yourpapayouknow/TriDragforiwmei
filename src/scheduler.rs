use std::os::windows::ffi::OsStrExt;
use std::{path::Path, slice};

use anyhow::{Context, Result};
use windows::core::w;
use windows::Win32::Foundation::{ERROR_FILE_NOT_FOUND, ERROR_SUCCESS};
use windows::Win32::System::Registry::{
    RegCloseKey, RegDeleteValueW, RegOpenKeyExW, RegSetValueExW, HKEY, HKEY_CURRENT_USER,
    KEY_SET_VALUE, REG_SZ,
};

pub fn setstp(enabled: bool) -> Result<()> {
    let command = if enabled {
        Some(startup_command(&std::env::current_exe()?)?)
    } else {
        None
    };
    let mut key = HKEY::default();
    unsafe {
        let opened = RegOpenKeyExW(
            HKEY_CURRENT_USER,
            w!(r"Software\Microsoft\Windows\CurrentVersion\Run"),
            None,
            KEY_SET_VALUE,
            &mut key,
        );
        if !enabled && opened == ERROR_FILE_NOT_FOUND {
            return Ok(());
        }
        opened
            .ok()
            .context("Cannot open the current user's Windows startup key")?;
        let result = set_value(key, command.as_deref());
        let _ = RegCloseKey(key);
        result
    }
}

unsafe fn set_value(key: HKEY, command: Option<&[u16]>) -> Result<()> {
    let value = w!("TriDragForIwmei");
    let status = match command {
        Some(command) => {
            let bytes = slice::from_raw_parts(command.as_ptr().cast::<u8>(), command.len() * 2);
            RegSetValueExW(key, value, None, REG_SZ, Some(bytes))
        }
        None => RegDeleteValueW(key, value),
    };
    if status == ERROR_SUCCESS || (command.is_none() && status == ERROR_FILE_NOT_FOUND) {
        Ok(())
    } else {
        status
            .ok()
            .context("Cannot update the current user's Windows startup entry")
    }
}

fn startup_command(path: &Path) -> Result<Vec<u16>> {
    let command: Vec<u16> = std::iter::once(u16::from(b'"'))
        .chain(path.as_os_str().encode_wide())
        .chain([u16::from(b'"'), 0])
        .collect();
    anyhow::ensure!(
        command.len() <= 260,
        "Windows startup commands are limited to 260 characters"
    );
    Ok(command)
}

#[cfg(test)]
mod tests {
    use super::*;
    use windows::core::PCWSTR;
    use windows::Win32::System::Registry::{
        RegCreateKeyExW, RegDeleteKeyW, RegGetValueW, KEY_QUERY_VALUE, REG_OPTION_VOLATILE,
        RRF_RT_REG_SZ,
    };

    #[test]
    fn rejects_oversized_login_command() {
        assert!(startup_command(Path::new(&"a".repeat(260))).is_err());
    }

    #[test]
    fn verifies_quoted_unicode_and_exact_cleanup_in_volatile_registry_key() {
        let path = r"C:\Program Files\三指拖动\tridragforiwmei.exe";
        let cmd = startup_command(Path::new(path)).unwrap();
        assert_eq!(cmd.last(), Some(&0));
        assert_eq!(
            String::from_utf16(&cmd[..cmd.len() - 1]).unwrap(),
            format!("\"{path}\"")
        );
        let unique = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let name: Vec<u16> = format!(
            r"Software\TriDragRegistryTest-{}-{unique}",
            std::process::id()
        )
        .encode_utf16()
        .chain([0])
        .collect();

        struct TestKey(HKEY, Vec<u16>);
        impl Drop for TestKey {
            fn drop(&mut self) {
                unsafe {
                    let _ = RegCloseKey(self.0);
                    let _ = RegDeleteKeyW(HKEY_CURRENT_USER, PCWSTR(self.1.as_ptr()));
                }
            }
        }
        unsafe {
            // This has no connection to the current account's actual autostart key.
            let mut key = HKEY::default();
            RegCreateKeyExW(
                HKEY_CURRENT_USER,
                PCWSTR(name.as_ptr()),
                None,
                None,
                REG_OPTION_VOLATILE,
                KEY_SET_VALUE | KEY_QUERY_VALUE,
                None,
                &mut key,
                None,
            )
            .ok()
            .unwrap();
            let _cleanup = TestKey(key, name);
            let sibling = w!("Unrelated");
            RegSetValueExW(key, sibling, None, REG_SZ, Some(&[b'x', 0, 0, 0]))
                .ok()
                .unwrap();
            set_value(key, Some(&cmd)).unwrap();
            let mut output = [0u16; 260];
            let mut bytes = (output.len() * 2) as u32;
            let value = w!("TriDragForIwmei");
            RegGetValueW(
                key,
                None,
                value,
                RRF_RT_REG_SZ,
                None,
                Some(output.as_mut_ptr().cast()),
                Some(&mut bytes),
            )
            .ok()
            .unwrap();
            assert_eq!(&output[..bytes as usize / 2], cmd);
            set_value(key, None).unwrap();
            set_value(key, None).unwrap();
            assert_eq!(
                RegGetValueW(
                    key,
                    None,
                    value,
                    RRF_RT_REG_SZ,
                    None,
                    None,
                    Some(&mut bytes)
                ),
                ERROR_FILE_NOT_FOUND
            );
            RegGetValueW(
                key,
                None,
                sibling,
                RRF_RT_REG_SZ,
                None,
                None,
                Some(&mut bytes),
            )
            .ok()
            .unwrap();
        }
    }
}
