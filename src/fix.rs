use core::mem::size_of;
use core::ptr::{null, null_mut};
use windows_sys::Win32::Foundation::{HWND, LPARAM, POINT, RECT};
use windows_sys::Win32::UI::WindowsAndMessaging::*;
use windows_sys::core::{BOOL, w};

pub fn is_explorer(hwnd: HWND) -> bool {
    class_is(hwnd, "CabinetWClass")
}

pub fn scan_visible() {
    unsafe {
        let mut root = null_mut();
        loop {
            root = FindWindowExW(null_mut(), root, w!("CabinetWClass"), null());
            if root.is_null() {
                return;
            }
            repair(root);
        }
    }
}

pub fn repair(root: HWND) {
    unsafe {
        if IsIconic(root) != 0 || IsWindowVisible(root) == 0 {
            return;
        }
        let thread = GetWindowThreadProcessId(root, null_mut());
        let mut popup = null_mut();
        loop {
            popup = FindWindowExW(
                null_mut(),
                popup,
                w!("Microsoft.UI.Content.PopupWindowSiteBridge"),
                null(),
            );
            if popup.is_null() {
                return;
            }
            if IsWindowVisible(popup) != 0
                && GetWindow(popup, GW_OWNER) == root
                && GetWindowThreadProcessId(popup, null_mut()) == thread
                && blocks_file_view(root, popup, thread)
            {
                ShowWindowAsync(popup, SW_HIDE);
                return;
            }
        }
    }
}

fn class_is(hwnd: HWND, expected: &str) -> bool {
    let mut name = [0; 24];
    let len = unsafe { GetClassNameW(hwnd, name.as_mut_ptr(), name.len() as i32) };
    len as usize == expected.len()
        && name
            .iter()
            .zip(expected.bytes())
            .all(|(&a, b)| a == u16::from(b))
}

fn blocks_file_view(root: HWND, popup: HWND, thread: u32) -> bool {
    let mut gui = GUITHREADINFO {
        cbSize: size_of::<GUITHREADINFO>() as u32,
        ..Default::default()
    };
    let mut view = RECT::default();
    let mut rect = RECT::default();
    unsafe {
        // 正常编辑地址栏和搜索框时，下拉建议仍需接收鼠标。
        if GetGUIThreadInfo(thread, &mut gui) == 0
            || class_is(gui.hwndFocus, "InputSiteWindowClass")
        {
            return false;
        }
        EnumChildWindows(root, Some(find_view), (&raw mut view) as LPARAM);
        if GetWindowRect(popup, &mut rect) == 0 {
            return false;
        }
        let Some(point) = overlap_point(view, rect) else {
            return false;
        };
        // 只处理屏幕上实际挡住列表的弹窗，不能仅凭同名窗口判断。
        WindowFromPoint(point) == popup
    }
}

unsafe extern "system" fn find_view(hwnd: HWND, data: LPARAM) -> BOOL {
    unsafe {
        if IsWindowVisible(hwnd) != 0
            && class_is(hwnd, "SHELLDLL_DefView")
            && GetWindowRect(hwnd, data as *mut RECT) != 0
        {
            return 0;
        }
    }
    1
}

fn overlap_point(view: RECT, popup: RECT) -> Option<POINT> {
    let left = view.left.max(popup.left);
    let right = view.right.min(popup.right);
    let bottom = view.bottom.min(popup.bottom);
    // 地址建议从列表上方展开，跨过文件区中线。右侧搜索建议通常不跨中线。
    let middle = view.left.midpoint(view.right);
    if popup.top >= view.top || bottom <= view.top || left >= middle || right <= middle {
        return None;
    }
    Some(POINT {
        x: left.midpoint(right),
        y: view.top.midpoint(bottom),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    const VIEW: RECT = RECT {
        left: 329,
        top: 193,
        right: 2100,
        bottom: 1491,
    };

    #[test]
    fn address_popup_over_file_list() {
        let popup = RECT {
            left: 287,
            top: 106,
            right: 1895,
            bottom: 707,
        };
        let p = overlap_point(VIEW, popup).unwrap();
        assert_eq!((p.x, p.y), (1112, 450));
    }

    #[test]
    fn skip_other_popups() {
        let search = RECT {
            left: 1875,
            top: 106,
            right: 2550,
            bottom: 707,
        };
        let menu = RECT {
            left: 1000,
            top: 300,
            right: 1500,
            bottom: 700,
        };
        let above = RECT {
            left: 300,
            top: 10,
            right: 1800,
            bottom: VIEW.top,
        };
        for popup in [search, menu, above] {
            assert!(overlap_point(VIEW, popup).is_none());
        }
    }
}
