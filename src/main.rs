#![windows_subsystem = "windows"]
#![cfg_attr(not(test), no_std, no_main)]

mod fix;
mod startup;

use core::mem::size_of;
use core::ptr::{null, null_mut};
use core::sync::atomic::{AtomicU32, Ordering::Relaxed};
use windows_sys::Win32::Foundation::{HWND, LPARAM, LRESULT, POINT, WPARAM};
use windows_sys::Win32::System::LibraryLoader::GetModuleHandleW;
use windows_sys::Win32::UI::{Accessibility::*, HiDpi::*, Shell::*, WindowsAndMessaging::*};
use windows_sys::core::{PCWSTR, w};

const CLASS: PCWSTR = w!("ExplorerPopupFix.Tray");
const TITLE: PCWSTR = w!("资源管理器弹窗修复");
const TRAY: u32 = WM_APP + 1;
const SCAN: u32 = WM_APP + 2;
static TASKBAR_CREATED: AtomicU32 = AtomicU32::new(0);

// 未优化的 MSVC 构建会调用运行库的 memcpy 和 memset。
#[cfg(not(test))]
#[link(name = "vcruntime")]
unsafe extern "C" {}

#[cfg(not(test))]
#[panic_handler]
fn panic(_: &core::panic::PanicInfo) -> ! {
    unsafe { windows_sys::Win32::System::Threading::ExitProcess(1) }
}

// Rust 的 MSVC 目标在 windows 子系统也用 mainCRTStartup 作为入口。
#[cfg_attr(not(test), unsafe(export_name = "mainCRTStartup"))]
pub extern "system" fn start() -> u32 {
    unsafe {
        SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        let existing = FindWindowW(CLASS, null());
        if !existing.is_null() {
            PostMessageW(existing, SCAN, 0, 0);
            return 0;
        }
        if let Err(message) = run() {
            MessageBoxW(null_mut(), message, TITLE, MB_ICONERROR);
            return 1;
        }
    }
    0
}

fn run() -> Result<(), PCWSTR> {
    let tray = create_window()?;
    unsafe {
        let hook = SetWinEventHook(
            EVENT_SYSTEM_MINIMIZEEND,
            EVENT_SYSTEM_MINIMIZEEND,
            null_mut(),
            Some(on_restore),
            0,
            0,
            WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS,
        );
        if hook.is_null() {
            return Err(w!("无法监听窗口还原事件，程序已退出。"));
        }
        if !notify(tray, NIM_ADD) {
            UnhookWinEvent(hook);
            return Err(w!("无法添加托盘图标，程序已退出。"));
        }
        fix::scan_visible();
        let mut msg = MSG::default();
        while GetMessageW(&mut msg, null_mut(), 0, 0) > 0 {
            DispatchMessageW(&msg);
        }
        UnhookWinEvent(hook);
        notify(tray, NIM_DELETE);
        DestroyWindow(tray);
    }
    Ok(())
}

fn create_window() -> Result<HWND, PCWSTR> {
    unsafe {
        let instance = GetModuleHandleW(null());
        TASKBAR_CREATED.store(RegisterWindowMessageW(w!("TaskbarCreated")), Relaxed);
        let class = WNDCLASSW {
            lpfnWndProc: Some(window_proc),
            hInstance: instance,
            lpszClassName: CLASS,
            ..Default::default()
        };
        RegisterClassW(&class);
        let hwnd = CreateWindowExW(
            WS_EX_TOOLWINDOW,
            CLASS,
            TITLE,
            WS_POPUP,
            0,
            0,
            0,
            0,
            null_mut(),
            null_mut(),
            instance,
            null(),
        );
        if hwnd.is_null() {
            return Err(w!("无法创建托盘窗口，程序已退出。"));
        }
        Ok(hwnd)
    }
}

unsafe extern "system" fn on_restore(
    _: HWINEVENTHOOK,
    _: u32,
    root: HWND,
    _: i32,
    _: i32,
    _: u32,
    _: u32,
) {
    if fix::is_explorer(root) {
        // MINIMIZEEND 在还原开始时发出。用窗口句柄区分同时还原的多个窗口。
        unsafe {
            SetTimer(FindWindowW(CLASS, null()), root as usize, 250, None);
        }
    }
}

unsafe extern "system" fn window_proc(hwnd: HWND, msg: u32, wp: WPARAM, lp: LPARAM) -> LRESULT {
    unsafe {
        match msg {
            WM_TIMER => {
                KillTimer(hwnd, wp);
                fix::repair(wp as HWND);
            }
            SCAN => fix::scan_visible(),
            TRAY if matches!(lp as u32, WM_LBUTTONUP | WM_RBUTTONUP) => tray_menu(hwnd),
            WM_CLOSE => PostQuitMessage(0),
            _ if msg == TASKBAR_CREATED.load(Relaxed) => {
                notify(hwnd, NIM_ADD);
            }
            _ => return DefWindowProcW(hwnd, msg, wp, lp),
        }
    }
    0
}

// 16×16 的窗口和对勾，两个单色掩码总计 64 字节。
const AND_MASK: [u8; 32] = [
    0xff, 0xff, 0x80, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x01, 0xff, 0xff,
];
const XOR_MASK: [u8; 32] = [
    0x00, 0x00, 0x00, 0x00, 0x3f, 0xfc, 0x43, 0xfe, 0x00, 0x00, 0x7f, 0xfe, 0x7f, 0xe6, 0x7f, 0xce,
    0x7f, 0x9e, 0x73, 0x3e, 0x78, 0x7e, 0x7c, 0xfe, 0x7f, 0xfe, 0x3f, 0xfc, 0x00, 0x00, 0x00, 0x00,
];

fn notify(hwnd: HWND, action: NOTIFY_ICON_MESSAGE) -> bool {
    let mut data = NOTIFYICONDATAW {
        cbSize: size_of::<NOTIFYICONDATAW>() as u32,
        hWnd: hwnd,
        uID: 1,
        uFlags: NIF_ICON | NIF_MESSAGE | NIF_TIP,
        uCallbackMessage: TRAY,
        ..Default::default()
    };
    unsafe {
        if action == NIM_DELETE {
            return Shell_NotifyIconW(action, &data) != 0;
        }
        data.hIcon = CreateIcon(
            GetModuleHandleW(null()),
            16,
            16,
            1,
            1,
            AND_MASK.as_ptr(),
            XOR_MASK.as_ptr(),
        );
        let tip = w!("资源管理器弹窗修复 · 点击查看菜单");
        for (i, dst) in data.szTip.iter_mut().enumerate() {
            let ch = *tip.add(i);
            if ch == 0 {
                break;
            }
            *dst = ch;
        }
        let ok = Shell_NotifyIconW(action, &data) != 0;
        DestroyIcon(data.hIcon);
        ok
    }
}

fn tray_menu(hwnd: HWND) {
    let enabled = startup::enabled();
    unsafe {
        let menu = CreatePopupMenu();
        AppendMenuW(menu, MF_STRING, 1, w!("检查可见窗口"));
        let check = if enabled { MF_CHECKED } else { MF_UNCHECKED };
        AppendMenuW(menu, MF_STRING | check, 3, w!("开机自启"));
        AppendMenuW(menu, MF_SEPARATOR, 0, null());
        AppendMenuW(menu, MF_STRING, 2, w!("退出弹窗修复"));
        let mut cursor = POINT::default();
        GetCursorPos(&mut cursor);
        SetForegroundWindow(hwnd);
        let choice = TrackPopupMenu(
            menu,
            TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_BOTTOMALIGN,
            cursor.x,
            cursor.y,
            0,
            hwnd,
            null(),
        );
        DestroyMenu(menu);
        PostMessageW(hwnd, WM_NULL, 0, 0);
        match choice {
            1 => {
                PostMessageW(hwnd, SCAN, 0, 0);
            }
            2 => PostQuitMessage(0),
            3 => {
                if !startup::set(!enabled) {
                    MessageBoxW(
                        hwnd,
                        w!("未能更改开机自启。请检查程序路径和当前账户的启动项权限。"),
                        TITLE,
                        MB_ICONERROR,
                    );
                }
            }
            _ => {}
        }
    }
}
