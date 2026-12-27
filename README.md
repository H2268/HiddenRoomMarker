# Hidden Room Marker

<p align="center">
  <img src="preview.png" alt="Hidden Room Marker" width="320" />
</p>

A lightweight quality-of-life mod for **The Binding of Isaac: Repentance / Repentance+** that toggles secret room markers on the minimap and displays Soul of Cain-style blue door outlines on valid secret-room wall slots.

- **Steam Workshop**: https://steamcommunity.com/sharedfiles/filedetails/?id=3863714584

---

## 功能说明（中文）

1. **按 `右 Alt`（切换开关）**：在小地图上显示 / 隐藏本层所有未访问的隐藏房：
   - 普通隐藏房（Secret Room）
   - 超级隐藏房（Super Secret Room）
   - 红色隐藏房 / 究极隐藏房（Ultra Secret Room）
   - 兼容原版小地图、`MinimapAPI` 以及 `Repentance+`。

2. **按 `右 Ctrl`（切换开关）**：在当前房间墙面上显示 / 隐藏**蓝色发光门框**（复用原版该隐魂石 / 红钥匙门框动画并重着色为蓝色，方便与原版红框区分）：
   - 专为 `2×1`、`1×2`、`2×2` 及 4 种 `L` 型大房间设计，炸隐藏房时一眼对准门位。
   - 自动按原版隐藏房生成规则过滤不可能刷出隐藏房的位置：
     - 排除当前房间布局禁门及门前被石头 / 深坑 / 铁块堵住的门位；
     - 跨房间检查相邻格四周已存在房间的 `Data.Doors` 位掩码，排除在隔壁房间已被堵死的格子；
     - 排除地图边界外以及 Boss 房 / 恶魔房 / 天使房等禁止相邻的特殊房周围；
     - 真实存在的未开启隐藏房 / 超级隐藏房 / 红色隐藏房门位必定保留显示。

## Features (English)

1. **Press `Right Alt` (toggle)**: Reveal or hide all unvisited **Secret Rooms**, **Super Secret Rooms**, and **Ultra Secret Rooms** on the current floor's minimap (compatible with vanilla minimap, `MinimapAPI`, and `Repentance+`).
2. **Press `Right Ctrl` (toggle)**: Show or hide **Soul of Cain-style glowing blue door outlines** on walls that can legitimately lead to a secret room—ideal for aligning bombs in large (`2x1`, `1x2`, `2x2`, L-shaped) rooms. Automatically filters out impossible placements (blocked entrances, blocked neighboring room door slots, map borders, and cells adjacent to Boss/Devil/Angel rooms).

## Installation

- Subscribe on Steam Workshop: https://steamcommunity.com/sharedfiles/filedetails/?id=3863714584
- Or copy this folder into `<Isaac Install Dir>/mods/hiddenRoomMarker/`.
