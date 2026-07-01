# 学生成绩数据库 SQL 模式说明

这一版把核心业务从“后端 API 调 SQL”改成“数据库 SQL 层直接提供能力”。适合数据库课程提交、答辩展示和 SQL 脚本检查。

## 1. 文件

- `sql/sql_mode/student_grade_sql_mode.sql`：SQL 模式总脚本，建库、建表、建视图、建存储过程、建触发器。
- `sql/sql_mode/sample_data.sql`：样例数据和演示查询。
- `docs/API接口文档.md`：仍保留，方便需要 Web API 时对照。

## 2. 运行

```cmd
mysql -u root -p < sql\sql_mode\student_grade_sql_mode.sql
mysql -u root -p < sql\sql_mode\sample_data.sql
```

默认数据库名：

```sql
student_grade_sql_mode
```

如果导入 `student_grade_sql_mode.sql` 报很多语法错误，先试兼容版：

```cmd
mysql -u root -p < sql\sql_mode\student_grade_sql_mode_compatible.sql
mysql -u root -p < sql\sql_mode\sample_data.sql
```

## 2.1 常见报错

| 现象 | 原因 | 处理 |
|---|---|---|
| `Unknown collation: utf8mb4_0900_ai_ci` | MySQL 5.7 或 MariaDB 不支持 MySQL 8 的排序规则 | 用 `student_grade_sql_mode_compatible.sql` |
| `DELIMITER` 附近报错 | 工具没有按“脚本”方式执行，或逐句执行导致存储过程被拆开 | 用 `cmd.exe` 的 `mysql -u root -p < ...`，或 Workbench/Navicat 的运行整个脚本 |
| PowerShell 提示 `<` 不可用 | PowerShell 不支持这种输入重定向写法 | 打开 `cmd.exe` 运行命令 |
| `Can't connect to MySQL server (10061)` | MySQL 服务没启动 | 启动 MySQL 服务后再导入 |
| 编辑器里 `CHECK/SIGNAL/DELIMITER` 标红 | 编辑器 SQL 方言不是 MySQL | 不代表脚本一定错，以 MySQL 执行结果为准 |
| 中文变成乱码 | 文件编码或客户端编码不对 | 用 UTF-8 打开，执行前设置连接字符集为 utf8mb4 |

## 3. 3NF 设计

核心表：

- `department`：院系。
- `major`：专业，外键指向院系。
- `course`：课程，外键指向开课院系。
- `teacher`：教师，外键指向所属院系。
- `student`：学生，外键指向专业、主修院系、辅修院系。
- `teacher_course`：教师与课程的多对多关系。
- `grade`：学生与课程的多对多关系实体，记录学期与分数。

设计说明：

- 每张表字段只描述本实体，不把院系名称、专业名称等冗余复制到学生或课程表。
- 学生已修学分是可计算字段，由触发器在成绩变化后维护。
- 教师-课程、学生-课程关系拆成关系表/业务表，避免多值属性。

## 4. 完整性约束

- 主键：所有实体表和关系表均定义主键。
- 唯一约束：院系代码、院系名称、学生身份证号、教师课程复合键等。
- 外键约束：专业、课程、教师、学生、成绩、授课关系均显式定义外键。
- 检查约束：成绩 `0-100`，学分非负，学位等级限制为 `本科/硕士/博士`，年级范围合法。
- 删除规则：被引用的院系、专业、课程、教师、学生不能随意删除，存储过程会给出业务错误。

## 5. 视图

常用查询直接通过视图完成：

```sql
SELECT * FROM v_course_list;
SELECT * FROM v_student_detail WHERE student_id = 'S001';
SELECT * FROM v_teacher_course WHERE teacher_id = 'T001';
SELECT * FROM v_grade_detail WHERE student_id = 'S001';
SELECT * FROM v_grade_statistics_overall;
SELECT * FROM v_grade_statistics_by_course WHERE course_id = 'C001';
```

## 6. 存储过程

院系：

```sql
CALL sp_create_department('CS', '计算机学院', 'A楼301', '010-10000001');
CALL sp_update_department(1, 'CS', '计算机学院', 'A楼302', '010-10000009');
CALL sp_delete_department(1);
```

专业：

```sql
CALL sp_create_major('软件工程', 1, 140, 36);
CALL sp_update_major(1, '软件工程', 1, 145, 36);
CALL sp_delete_major(1);
```

课程：

```sql
CALL sp_create_course('C001', '数据库系统', '关系数据库与 SQL', 64, 4, '本科', 1);
CALL sp_update_course('C001', '数据库系统', '事务、索引、范式', 64, 4, '本科', 1);
CALL sp_delete_course('C001');
```

教师与授课：

```sql
CALL sp_create_teacher('T001', '张老师', 1);
CALL sp_assign_teacher_course('T001', 'C001');
CALL sp_remove_teacher_course('T001', 'C001');
CALL sp_delete_teacher('T001');
```

学生：

```sql
CALL sp_create_student(
  'S001', '李同学', '110101200501010011', '9号楼302',
  '北京市海淀区', '13800000000', '2005-01-01', '男',
  2023, 1, 1, NULL, '本科', '123456'
);
```

成绩：

```sql
CALL sp_upsert_grade('S001', 'C001', '2025-Fall', 92);
CALL sp_delete_grade('S001', 'C001', '2025-Fall');
```

`sp_upsert_grade` 会插入或更新成绩；触发器会自动重算学生 `earned_credits`。

## 7. 与 API 功能对应

| 原功能 | SQL 模式 |
|---|---|
| 查询课程列表 | `SELECT * FROM v_course_list` |
| 查询学生信息 | `SELECT * FROM v_student_detail` |
| 查询教师授课 | `SELECT * FROM v_teacher_course` |
| 查询成绩 | `SELECT * FROM v_grade_detail` |
| 成绩统计 | `v_grade_statistics_overall`, `v_grade_statistics_by_course` |
| 新增/修改/删除实体 | `CALL sp_create_*`, `CALL sp_update_*`, `CALL sp_delete_*` |
| 录入/修改成绩 | `CALL sp_upsert_grade(...)` |
| 删除成绩 | `CALL sp_delete_grade(...)` |

## 8. 说明

SQL 模式版仍保留上一版的桌面端和 FastAPI 文件，但提交数据库课程时可以重点提交：

- `sql/sql_mode/student_grade_sql_mode.sql`
- `sql/sql_mode/sample_data.sql`
- `docs/SQL模式说明.md`
- `docs/er/ER图.pdf` 或 `docs/er/schema.png`
