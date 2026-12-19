use std::fs::{self, OpenOptions};

use anyhow::{Context, Result};
use log::info;
use simplelog::{Config as LogConfig, LevelFilter, WriteLogger};
use windows::core::w;
use windows::Win32::Foundation::{CloseHandle, GetLastError, ERROR_ALREADY_EXISTS, HANDLE};
use windows::Win32::System::Threading::CreateMutexW;

pub fn initlog() -> Result<()> {
    let path = crate::config::cfgpath()?.with_file_name("tridragforiwmei.log");
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir)?;
    }
    let file = OpenOptions::new()
        .create(true)
        .append(true)
        .open(&path)
        .context("打开日志文件失败")?;
    WriteLogger::init(LevelFilter::Info, LogConfig::default(), file).context("初始化日志失败")?;
    info!("Log file: {:?}", path);
    Ok(())
}

// Local scopes the mutex to the current interactive Windows session.
pub fn snglinst() -> Result<SnglInst> {
    unsafe {
        let handle = CreateMutexW(None, false, w!(r"Local\TriDragForIwmeiSingleInstance"))?;
        if GetLastError() == ERROR_ALREADY_EXISTS {
            CloseHandle(handle)?;
            anyhow::bail!("当前会话已有实例在运行");
        }
        Ok(SnglInst(handle))
    }
}
pub struct SnglInst(HANDLE);
impl Drop for SnglInst {
    fn drop(&mut self) {
        unsafe {
            let _ = CloseHandle(self.0);
        }
    }
}
