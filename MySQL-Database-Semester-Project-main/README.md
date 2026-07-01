# 学生成绩数据库系统

复旦《数据库及实现》课程项目 (题目四). MySQL 8 + Python 3.12 + PyQt6 桌面应用.

满足 3NF; 含完整性约束 (实体 / 参照 / CHECK); JSON 操作日志; bcrypt+HMAC 凭据;
ER 图独立弹窗; 18 业务表 + 1 元数据表全部可浏览/编辑/导入导出.

**M2 已实现**:
- 表格双击编辑 + 黄色脏单元格 + 撤销/恢复 (Ctrl+Z/Y)
- 「保存 Ctrl+S」一次事务批量提交; 失败全部回滚
- 切页/退出前未保存改动弹窗
- 新增 (按 ColSpec 渲染表单含 FK 下拉) / 删除 (软删 status=0)
- CSV/XLSX 导入向导 (字段映射 + 预检 + 事务提交) / 导出
- 自定义 SQL 控制台 (Ctrl+L); admin 全权 / editor 禁 DROP+TRUNCATE / viewer 仅 SELECT
- 操作日志查询页 (按 actor/table/action/时间窗筛选)
- 真实课程数据导入: `tools/import_md_table.py` 解析 PDF→识别 md, 灌入 641 课程 / 1378 开课 / 729 教师 / 48 院系

## 一键启动

1. 确认 MySQL 8 服务已运行 (`net start MySQL`)
2. **首次** 双击 `install.bat` 自动用清华源装齐 Python 依赖 (已装则跳过)
3. 双击 `start.bat`
4. 登录: `admin / admin123` (或 `editor / demo123` / `viewer / demo123`)

## 环境配置 (一键)

`install.bat` 自动按以下顺序检测 / 安装:

1. 选解释器: `runtime\python.exe` → `D:\Anaconda\envs\py312\python.exe` → PATH 中的 `python`
2. 升级 pip (清华镜像)
3. 检测 8 个核心包 — 已装则跳过, 缺失列出
4. 用 `https://pypi.tuna.tsinghua.edu.cn/simple` 装 `requirements.txt`
5. 复检全部能 import

参数:

| 命令 | 用途 |
|------|------|
| `install.bat`                  | 自动选最佳解释器 (默认) |
| `install.bat -Target conda`    | 强制装到 D:\Anaconda\envs\py312 |
| `install.bat -Target system`   | 装到 PATH 上的 python |
| `install.bat -Target runtime`  | 装到 runtime\python.exe (打包用) |
| `install.bat -Force`           | 全部包重装一遍 |

`start.bat` 启动时会自检依赖, 缺失会要求你先跑 `install.bat`.

`start.bat` 会按以下顺序选择 Python 解释器:
1. `runtime\python.exe` (打包用 embeddable, M3 阶段填充)
2. `D:\Anaconda\envs\py312\python.exe` (开发期 fallback)
3. PATH 中的 `python`

## 系统要求

- Windows 10+
- MySQL 8.0+ (本机 127.0.0.1:3306, root 用户; 见 `config.toml`)
- Python 3.12+ 含: PyQt6, PyMySQL, bcrypt, pandas, openpyxl, Faker, qdarktheme, pdfplumber

## 首次部署

```cmd
:: 0. 装齐 Python 依赖 (清华源, 已装则跳过)
install.bat

:: 1. 应用 schema
mysql -u root < sql\ddl\001_schema.sql

:: 2. 灌样例数据 (18 张表全部填齐, 共 ~36000 行)
"D:\Anaconda\envs\py312\python.exe" tools\gen_fixtures.py

:: 3. (可选) 提取真实课程数据 (PDF -> CSV)
"D:\Anaconda\envs\py312\python.exe" tools\extract_courses_pdf.py
"D:\Anaconda\envs\py312\python.exe" tools\import_md_table.py

:: 4. 启动
start.bat
```

## FastAPI 接口版

项目根目录已补充 `student_grade_backend.py`，对应题面与 ER 图中的 7 张核心表
(`department / major / course / teacher / student / teacher_course / grade`)。
它与桌面端增强版相互独立，默认数据库名为 `student_grade_db`：

```cmd
mysql -u root -p < sql\ddl\002_fastapi_core_schema.sql
pip install -r requirements.txt
uvicorn student_grade_backend:app --reload --host 0.0.0.0 --port 8000
```

API 说明见 `docs\API接口文档.md`。连接参数可通过 `DB_HOST / DB_PORT / DB_USER / DB_PASSWORD / DB_NAME` 覆盖。

## SQL 模式版

如果课程提交或答辩需要“SQL 模式”，可直接使用 `sql\sql_mode\student_grade_sql_mode.sql`。
这一版把核心功能放在 MySQL 的表、约束、视图、存储过程和触发器中：

```cmd
mysql -u root -p < sql\sql_mode\student_grade_sql_mode.sql
mysql -u root -p < sql\sql_mode\sample_data.sql
```

如果同学电脑上 MySQL 版本较旧、MariaDB/Navicat/DBeaver 标红较多，优先导入兼容版：

```cmd
mysql -u root -p < sql\sql_mode\student_grade_sql_mode_compatible.sql
mysql -u root -p < sql\sql_mode\sample_data.sql
```

说明见 `docs\SQL模式说明.md`。

## 目录结构

```
.\
├── start.bat                  一键启动
├── start_api.bat              FastAPI 接口启动
├── student_grade_backend.py   FastAPI 核心 7 表接口
├── config.toml                MySQL 连接 + HMAC 盐 + UI 设置
├── README.md                  本文件
├── DESIGN.md                  设计文档 (评分对齐 6 项)
├── runtime\                   内置 embeddable Python (打包用, 开发期空)
├── app\                       应用代码包
│   ├── __main__.py
│   ├── config.py
│   ├── backend\               连接池 / 仓储 / 安全 / 审计
│   └── ui\                    PyQt6 主窗口 / 对话框 / 控件
├── sql\
│   ├── ddl\                   建表 SQL (按编号迁移)
│   ├── sql_mode\              SQL 模式总脚本 + 样例数据
│   ├── seed\                  生成器输出
│   └── views\                 GPA 等报表视图
├── tools\                     生成器 / 提取器 / 烟雾测试
├── data\                      PDF 提取与导入用数据
├── logs\                      JSON 操作日志 (按日轮转 .jsonl)
├── backups\                   mysqldump 输出
└── docs\
    └── er\                    ER 图源 + 渲染产物 + 润色指南
```

每个子目录有 `readme_for_<dirname>.md` 详细说明每个文件的作用与调用关系.

## 常见问题

| 现象 | 排查 |
|------|------|
| `Can't connect to MySQL server (10061)` | MySQL 服务未启动: `net start MySQL` |
| `Access denied for user 'root'` | 修改 `config.toml` 中 `[mysql] password` |
| 启动后提示缺包  | 双击 `install.bat` (清华镜像一键装) |
| 启动后表是空的 | 跑 `python tools\gen_fixtures.py` 填样例数据 |
| ER 图弹窗显示"未找到" | 渲染 mermaid: `mmdc -i docs\er\schema.mmd -o docs\er\schema.png` |
| 中文显示成 ?? | 确认数据库 `CHARACTER SET utf8mb4` |

## 故障排查工具

```cmd
"D:\Anaconda\envs\py312\python.exe" tools\smoke_test.py     :: 后端健康检查
"D:\Anaconda\envs\py312\python.exe" tools\gui_smoke_test.py :: GUI 离屏启动检查
```

## 许可

课程项目, 仅供学习参考. 严禁商用或代码抄袭.
