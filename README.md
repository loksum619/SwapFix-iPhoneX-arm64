# SwapFix (iPhone X / iOS 16.7.16 `20H392` `arm64` Port)

適用於 **iPhone X (`iPhone10,6`) / iOS 16.7.16 (`20H392`)** 的 RootHide 越獄移植版（`arm64` 原生執行檔 + `iphoneos-arm64e` RootHide `.deb` 封裝）。

## 核心偏移（已於實機只讀探測＋寫後 `sysctl` 交叉校驗通過）

- `vm_num_swap_files_config`: `0x86E200`
- `vm_swapfile_hiwater_segs`: `0x86E290`
- `swapfile_reclaim_threshold_segs`: `0x86E298`
- `swapfile_reclam_minimum_segs`: `0x86E2A0`
- `kern.memorystatus_swap_all_apps`: `0x8ADAD8`
- `kern.memorystatus_freeze_pages_max`: `0x8AD99C`
- `kern.memorystatus_max_freeze_demotions_daily`: `0x8AD9AC`
- `kern.memorystatus_freeze_pages_min`: `0x8ADBC0`
- `kern.memorystatus_freeze_processes_max`: `0x8ADBCC`
- `kern.memorystatus_freeze_private_shared_pages_ratio`: `0x84D780`
- `kern.memorystatus_freeze_min_processes`: `0x84D770`
- `kern.memorystatus_freeze_max_candidate_band`: `0x84D9B8`

## 使用 GitHub Actions 自動編譯

1. 將此目錄初始化為 Git 倉庫並推送至 GitHub（`main` 或 `master` 分支）。
2. 進入 GitHub repo 的 **Actions** 頁籤，等待 `Build SwapFix arm64 deb` 執行完成。
3. 下載產物 `swapfix-iphone10_6-20H392-arm64-deb`（內含 `swapfix-iphone10_6-20H392-arm64.deb`）。
4. 傳到手機後透過 Sileo 或 `sudo dpkg -i swapfix-iphone10_6-20H392-arm64.deb` 安裝。

## 安全說明

- `swapfixd` 啟動時會先校驗 `hw.machine == iPhone10,6` 與 `kern.osversion == 20H392`，且所有變數皆先做讀前交叉驗證（`kread` 與 `sysctl` / 預設值比對），不符即安全中止、不寫入內核。
- 設定會保存在 `/var/mobile/Library/Preferences/com.loksum619.swapfix.plist`（RootHide 路徑自動對應），預設容量為 `2 GB`（可在「設定 → SwapFix」調整容量與要保護的 App）。
