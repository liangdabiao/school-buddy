# School Buddy — R36S 小学全科离线学习

「聪聪学堂」小学全科课程（语文/数学/英语/科学，一年级到六年级）的 R36S 掌机离线学习应用。**85 本教材 · 645 课 · 36,503 道带解析题目**，Godot 3.5.3 + FRT 运行时，PortMaster 三件套部署。

**内容授权**：课程数据来自 [wuwangzhang1216/congcong-school](https://github.com/wuwangzhang1216/congcong-school)（MIT），随库分发并在 App「关于与版权」页保留署名。

## 功能

- **四级导航**：学科（语/数/英/科）→ 年级 → 教材版本 → 单元课表
- **知识学习**：每课知识点 + 知识总结（核心概念 / 口诀 / 易错提醒）分页阅读
- **练习测验**：选择题、判断题即时判分；填空/计算题转「看题显答案自评」；每题显示上游解析
- **错题复习**：简化间隔重复（1/1/3/7 天），到期题自动进入复习队列
- **进度持久**：学习位置、测验成绩、连胜、XP 存档随端口目录保存

## 目录结构

```
school-buddy/
├── project.godot / export_presets.cfg / scenes/Main.tscn
├── scripts/            App.gd UIKit.gd Chrome.gd ContentRepository.gd ProgressStore.gd
├── data/               content.json（索引）+ units_<学科>.json × 4（转换产物，随库分发）
├── assets/fonts/       ui.ttf（DengXian 子集 + DejaVu 音标） code.ttf
└── tools/
    ├── extract_content.py   上游 output/ → data/*.json（--fetch 可自动下载）
    ├── prepare_fonts.py     字体子集 + cmap 缺字审计（强制零缺字）
    ├── smoke.gd             headless 数据断言（55,650 项）
    └── render_all.gd        截图复核
```

## 从源码构建

依赖：Godot 3.5.3、Python 3.12（Pillow / fontTools / PyYAML）、上游缓存 `.build/congcong-src/repo`。

```bash
python tools/extract_content.py        # 上游 → data/*.json（含分科拆分）
python tools/prepare_fonts.py          # 字体子集 + 拼音/IPA 缺字审计
godot --headless --path . --editor     # 资源导入（等待完成后再杀进程）
godot --headless --path . --script res://tools/smoke.gd   # 55k 项断言
mkdir -p .build/school-buddy
godot --headless --path . --export-pack "Linux/X11" .build/school-buddy/school-buddy.pck
godot --main-pack .build/school-buddy/school-buddy.pck --quit   # 独立加载验证
```

打包 zip（`school-buddy.sh` 在根 + `school-buddy/{pck,gptk}`）后部署到 R36S：

```bash
scp school-buddy.sh "$R36S_HOST:/roms/ports/school-buddy.sh"
scp school-buddy.pck school-buddy.gptk "$R36S_HOST:/roms/ports/school-buddy/"
ssh "$R36S_HOST" 'chmod +x /roms/ports/school-buddy.sh'
```

## 按键（R36S 实机 / PC 键盘映射）

| 掌机 | PC | 功能 |
|---|---|---|
| 十字键/摇杆 | WASD / 方向键 | 选择、翻页 |
| A | J / 空格 / 回车 | 确认 · 下一页 · 显示答案 |
| B | K / Esc | 返回 |
| X | L / X | 阅读页直接开始本课测验 |
| Select | P | 回首页 |
| Start | Esc | 退出 |
