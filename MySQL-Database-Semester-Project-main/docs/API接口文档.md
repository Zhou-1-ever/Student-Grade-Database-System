# 学生成绩管理系统 API 接口文档

本文档对应项目根目录的 `student_grade_backend.py`，技术栈为 FastAPI + PyMySQL + MySQL 8。

## 1. 启动

先执行核心 API 建表脚本：

```bash
mysql -u root -p < sql/ddl/002_fastapi_core_schema.sql
```

安装依赖并启动：

```bash
pip install -r requirements.txt
uvicorn student_grade_backend:app --reload --host 0.0.0.0 --port 8000
```

默认连接数据库 `student_grade_db`。可用环境变量覆盖：

```text
DB_HOST, DB_PORT, DB_USER, DB_PASSWORD, DB_NAME
```

## 2. 权限

接口使用请求头模拟角色权限：

```text
X-Role: admin | teacher | student
X-User-Id: 用户编号
```

权限规则：

- `admin`：可维护院系、专业、课程、教师、学生、成绩。
- `teacher`：可维护自己的授课关系；只能录入、修改、删除自己授课课程的成绩。
- `student`：只能查看自己的学生信息和成绩。

学生密码写入数据库前会转换为 PBKDF2 哈希，不保存明文。

## 3. 数据库表

核心 API 使用 ER 图中的 7 张表：

- `department(dept_id, dept_code, dept_name, office_location, phone)`
- `major(major_id, major_name, dept_id, required_credits_bachelor, required_credits_master)`
- `course(course_id, course_name, description, hours, credits, degree_level, dept_id)`
- `teacher(teacher_id, name, dept_id)`
- `student(student_id, name, id_card, dormitory, address, phone, birthday, gender, grade_year, major_id, major_dept_id, minor_dept_id, degree_level, earned_credits, password)`
- `teacher_course(teacher_id, course_id)`
- `grade(student_id, course_id, semester, score)`

约束包括主键、唯一键、外键、分数 `0-100`、学分非负、学位等级枚举、成绩变更后自动重算 `earned_credits`。

## 4. 接口清单

### 健康检查

`GET /health`

返回：

```json
{"status": "ok"}
```

### 院系

- `POST /departments`，管理员。`dept_code` 可不传，后端自动生成 `D001` 形式编号。
- `GET /departments`
- `GET /departments/{dept_id}`
- `PUT /departments/{dept_id}`，管理员。
- `DELETE /departments/{dept_id}`，管理员。被专业、课程、教师、学生引用时拒绝删除。

新增示例：

```json
{
  "dept_code": "CS",
  "dept_name": "计算机学院",
  "office_location": "A楼301",
  "phone": "010-12345678"
}
```

### 专业

- `POST /majors`，管理员。
- `GET /majors`
- `GET /majors/{major_id}`
- `PUT /majors/{major_id}`，管理员。
- `DELETE /majors/{major_id}`，管理员。被学生引用时拒绝删除。

### 课程

- `POST /courses`，管理员。`course_id` 可不传，后端自动生成 `C001` 形式编号。
- `GET /courses`
- `GET /courses/list`，返回课程编号、课程名、学时、学分、开课院系。
- `GET /courses/{course_id}`
- `PUT /courses/{course_id}`，管理员。
- `DELETE /courses/{course_id}`，管理员。被成绩或授课关系引用时拒绝删除。

### 教师

- `POST /teachers`，管理员。
- `GET /teachers`
- `GET /teachers/{teacher_id}`
- `PUT /teachers/{teacher_id}`，管理员。
- `DELETE /teachers/{teacher_id}`，管理员。存在授课关系时拒绝删除。

### 教师授课关系

- `POST /teacher-courses`，管理员或教师。教师只能维护自己的 `teacher_id`。
- `GET /teacher-courses`
- `DELETE /teacher-courses?teacher_id=T001&course_id=C001`，管理员或教师。

### 学生

- `POST /students`，管理员。
- `GET /students`，管理员/教师查看列表，学生只能看到自己。
- `GET /students/{student_id}`，管理员/教师查看任意学生，学生只能查看自己。
- `PUT /students/{student_id}`，管理员。
- `DELETE /students/{student_id}`，管理员。存在成绩记录时拒绝删除。

### 成绩

- `POST /grades`，管理员或任课教师。
- `GET /grades`，按角色过滤。
- `GET /grades/student/{student_id}`，学生仅能查自己；教师仅能看到自己授课课程的成绩。
- `GET /grades/course/{course_id}`，管理员或该课程任课教师。
- `PUT /grades/{student_id}/{course_id}/{semester}`，管理员或该课程任课教师。
- `DELETE /grades/{student_id}/{course_id}/{semester}`，管理员或该课程任课教师。

录入成绩示例：

```json
{
  "student_id": "S001",
  "course_id": "C001",
  "semester": "2025-Fall",
  "score": 92
}
```

### 成绩统计

- `GET /grades/statistics/overall`，按角色过滤统计范围。
- `GET /grades/statistics/course/{course_id}`，管理员或该课程任课教师。

### 搜索

- `GET /search/students?keyword=张三`，管理员或教师。
- `GET /search/courses?keyword=数据库`

## 5. 调用示例

```javascript
await axios.post(
  "/grades",
  { student_id: "S001", course_id: "C001", semester: "2025-Fall", score: 95 },
  { headers: { "X-Role": "teacher", "X-User-Id": "T001" } }
);
```

```javascript
const res = await axios.get("/grades/student/S001", {
  headers: { "X-Role": "teacher", "X-User-Id": "T001" }
});
```
