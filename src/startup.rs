use core::mem::size_of_val;
use core::ptr::null_mut;
use windows_sys::Win32::Foundation::ERROR_SUCCESS;
use windows_sys::Win32::System::LibraryLoader::GetModuleFileNameW;
use windows_sys::Win32::System::Registry::*;
use windows_sys::core::{PCWSTR, w};

const RUN: PCWSTR = w!(r"Software\Microsoft\Windows\CurrentVersion\Run");
const NAME: PCWSTR = w!("ExplorerPopupFix");

pub fn enabled() -> bool {
    let mut saved = [0u16; 261];
    let mut bytes = size_of_val(&saved) as u32;
    let status = unsafe {
        RegGetValueW(
            HKEY_CURRENT_USER,
            RUN,
            NAME,
            RRF_RT_REG_SZ,
            null_mut(),
            saved.as_mut_ptr().cast(),
            &mut bytes,
        )
    };
    status == ERROR_SUCCESS
        && command(&mut [0; 261]).is_some_and(|cmd| {
            bytes as usize == size_of_val(cmd) && cmd.iter().zip(&saved).all(|(a, b)| a == b)
        })
}

pub fn set(enable: bool) -> bool {
    if !enable {
        return unsafe { RegDeleteKeyValueW(HKEY_CURRENT_USER, RUN, NAME) == ERROR_SUCCESS };
    }
    let mut buf = [0; 261];
    let Some(cmd) = command(&mut buf) else {
        return false;
    };
    unsafe {
        RegSetKeyValueW(
            HKEY_CURRENT_USER,
            RUN,
            NAME,
            REG_SZ,
            cmd.as_ptr().cast(),
            size_of_val(cmd) as u32,
        ) == ERROR_SUCCESS
    }
}

// Run 命令行最多 260 个字符，双引号计入长度，结尾的 NUL 单独保留。
fn command(buf: &mut [u16; 261]) -> Option<&[u16]> {
    let path = &mut buf[1..260];
    let len =
        unsafe { GetModuleFileNameW(null_mut(), path.as_mut_ptr(), path.len() as u32) } as usize;
    if len == 0 || len >= path.len() {
        return None;
    }
    buf[0] = b'"' as u16;
    buf[len + 1] = b'"' as u16;
    buf[len + 2] = 0;
    Some(&buf[..len + 3])
}

#[cfg(test)]
mod tests {
    #[test]
    fn startup_command_quotes_current_executable() {
        use std::os::windows::ffi::OsStrExt;
        let exe = std::env::current_exe().unwrap();
        let mut expected = vec![34u16];
        expected.extend(exe.as_os_str().encode_wide());
        expected.extend([34, 0]);
        assert_eq!(super::command(&mut [0; 261]).unwrap(), expected);
    }
}
