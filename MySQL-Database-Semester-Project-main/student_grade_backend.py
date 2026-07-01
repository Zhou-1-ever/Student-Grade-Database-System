"""
Student Grade Management Backend
FastAPI + PyMySQL

Run:
  pip install fastapi uvicorn pymysql pydantic
  uvicorn student_grade_backend:app --reload --host 0.0.0.0 --port 8000

Environment variables:
  DB_HOST=127.0.0.1
  DB_PORT=3306
  DB_USER=root
  DB_PASSWORD=your_password
  DB_NAME=student_grade_db
"""

from __future__ import annotations

import base64
import hashlib
import os
import re
import secrets
from contextlib import contextmanager
from enum import Enum
from typing import Any, Dict, Iterable, List, Optional, Tuple

import pymysql
from fastapi import Depends, FastAPI, Header, HTTPException, Query, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field, field_validator


# ----------------------------
# Configuration
# ----------------------------
DB_CONFIG = {
    "host": os.getenv("DB_HOST", "127.0.0.1"),
    "port": int(os.getenv("DB_PORT", "3306")),
    "user": os.getenv("DB_USER", "root"),
    "password": os.getenv("DB_PASSWORD", ""),
    "database": os.getenv("DB_NAME", "student_grade_db"),
    "charset": "utf8mb4",
    "cursorclass": pymysql.cursors.DictCursor,
    "autocommit": False,
}


# ----------------------------
# App
# ----------------------------
app = FastAPI(
    title="Student Grade Management API",
    version="1.0.0",
    description="CRUD APIs for department, major, course, teacher, student, grade and teacher-course mapping.",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],  # replace with your frontend origin in production
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.exception_handler(pymysql.err.IntegrityError)
async def integrity_error_handler(request: Request, exc: pymysql.err.IntegrityError):
    return JSONResponse(
        status_code=status.HTTP_409_CONFLICT,
        content={"detail": "Database integrity constraint failed", "error": str(exc.args[1] if len(exc.args) > 1 else exc)},
    )


# ----------------------------
# RBAC helpers (demo-level)
# ----------------------------
class Role(str, Enum):
    admin = "admin"
    teacher = "teacher"
    student = "student"


def auth_context(
    x_role: Optional[str] = Header(default=None, alias="X-Role"),
    x_user_id: Optional[str] = Header(default=None, alias="X-User-Id"),
) -> Dict[str, Optional[str]]:
    return {"role": x_role, "user_id": x_user_id}


def require_roles(*roles: Role):
    allowed = {r.value for r in roles}

    def _dep(ctx: Dict[str, Optional[str]] = Depends(auth_context)):
        role = ctx.get("role")
        if role not in allowed:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=f"Permission denied. Required role(s): {sorted(allowed)}",
            )
        return ctx

    return _dep


# ----------------------------
# Database helpers
# ----------------------------
@contextmanager
def get_conn():
    conn = pymysql.connect(**DB_CONFIG)
    try:
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def fetch_all(sql: str, params: Tuple[Any, ...] = ()) -> List[Dict[str, Any]]:
    with get_conn() as conn:
        with conn.cursor() as cur:
            cur.execute(sql, params)
            return list(cur.fetchall())


def fetch_one(sql: str, params: Tuple[Any, ...] = ()) -> Optional[Dict[str, Any]]:
    with get_conn() as conn:
        with conn.cursor() as cur:
            cur.execute(sql, params)
            return cur.fetchone()


def execute(sql: str, params: Tuple[Any, ...] = ()) -> int:
    with get_conn() as conn:
        with conn.cursor() as cur:
            affected = cur.execute(sql, params)
            return affected


def exists(table: str, pk_col: str, pk_val: Any) -> bool:
    row = fetch_one(f"SELECT 1 AS ok FROM `{table}` WHERE `{pk_col}`=%s LIMIT 1", (pk_val,))
    return row is not None


def get_last_insert_id() -> int:
    with get_conn() as conn:
        return conn.insert_id()


def hash_password(raw_password: str) -> str:
    """Store a salted PBKDF2 hash instead of the original student password."""
    if raw_password.startswith("pbkdf2_sha256$"):
        return raw_password
    salt = secrets.token_hex(16)
    iterations = 200_000
    digest = hashlib.pbkdf2_hmac(
        "sha256", raw_password.encode("utf-8"), salt.encode("utf-8"), iterations
    )
    encoded = base64.b64encode(digest).decode("ascii")
    return f"pbkdf2_sha256${iterations}${salt}${encoded}"


def generate_code(prefix: str, table: str, column: str, width: int = 3) -> str:
    """Generate simple human-readable IDs such as C001 or D001."""
    rows = fetch_all(f"SELECT `{column}` AS code FROM `{table}` WHERE `{column}` LIKE %s", (f"{prefix}%",))
    max_no = 0
    pattern = re.compile(rf"^{re.escape(prefix)}(\d+)$")
    for row in rows:
        value = str(row.get("code") or "")
        match = pattern.match(value)
        if match:
            max_no = max(max_no, int(match.group(1)))
    return f"{prefix}{max_no + 1:0{width}d}"


def ensure_teacher_can_manage_course(ctx: Dict[str, Optional[str]], course_id: str):
    role = ctx.get("role")
    if role == Role.admin.value:
        return
    if role != Role.teacher.value:
        raise HTTPException(status_code=403, detail="Only admin or teacher can manage grades")
    teacher_id = ctx.get("user_id")
    if not teacher_id:
        raise HTTPException(status_code=403, detail="Missing X-User-Id for teacher role")
    row = fetch_one(
        "SELECT 1 FROM teacher_course WHERE teacher_id=%s AND course_id=%s",
        (teacher_id, course_id),
    )
    if not row:
        raise HTTPException(status_code=403, detail="Teacher is not assigned to this course")


# ----------------------------
# Common validation / business rules
# ----------------------------
def ensure_department_exists(dept_id: int):
    if not exists("department", "dept_id", dept_id):
        raise HTTPException(status_code=400, detail=f"Department {dept_id} does not exist.")


def ensure_major_exists(major_id: int):
    if not exists("major", "major_id", major_id):
        raise HTTPException(status_code=400, detail=f"Major {major_id} does not exist.")


def ensure_course_exists(course_id: str):
    if not exists("course", "course_id", course_id):
        raise HTTPException(status_code=400, detail=f"Course {course_id} does not exist.")


def ensure_teacher_exists(teacher_id: str):
    if not exists("teacher", "teacher_id", teacher_id):
        raise HTTPException(status_code=400, detail=f"Teacher {teacher_id} does not exist.")


def ensure_student_exists(student_id: str):
    if not exists("student", "student_id", student_id):
        raise HTTPException(status_code=400, detail=f"Student {student_id} does not exist.")


def recalc_earned_credits(student_id: str):
    """
    Recalculate earned credits:
    - count each course once
    - if any passing score (>=60) exists for that course, add its credits
    """
    sql = """
        SELECT COALESCE(SUM(c.credits), 0) AS earned_credits
        FROM course c
        JOIN (
            SELECT course_id, MAX(score) AS max_score
            FROM grade
            WHERE student_id = %s
            GROUP BY course_id
        ) g ON g.course_id = c.course_id
        WHERE g.max_score >= 60
    """
    row = fetch_one(sql, (student_id,))
    earned = int(row["earned_credits"] if row and row["earned_credits"] is not None else 0)
    execute("UPDATE student SET earned_credits=%s WHERE student_id=%s", (earned, student_id))


# ----------------------------
# Pydantic models
# ----------------------------
class DepartmentIn(BaseModel):
    dept_code: Optional[str] = Field(default=None, max_length=20)
    dept_name: str = Field(min_length=1, max_length=100)
    office_location: Optional[str] = Field(default=None, max_length=200)
    phone: Optional[str] = Field(default=None, max_length=20)


class DepartmentOut(DepartmentIn):
    dept_id: int


class MajorIn(BaseModel):
    major_name: str = Field(min_length=1, max_length=100)
    dept_id: int
    required_credits_bachelor: int = Field(ge=0)
    required_credits_master: int = Field(ge=0)


class MajorOut(MajorIn):
    major_id: int


class CourseIn(BaseModel):
    course_id: Optional[str] = Field(default=None, max_length=20)
    course_name: str = Field(min_length=1, max_length=150)
    description: Optional[str] = None
    hours: int = Field(ge=0)
    credits: int = Field(ge=0)
    degree_level: str = Field(min_length=1, max_length=20)
    dept_id: int


class CourseOut(CourseIn):
    course_id: str


class TeacherIn(BaseModel):
    teacher_id: str = Field(min_length=1, max_length=20)
    name: str = Field(min_length=1, max_length=50)
    dept_id: int


class TeacherOut(TeacherIn):
    pass


class StudentIn(BaseModel):
    student_id: str = Field(min_length=1, max_length=20)
    name: str = Field(min_length=1, max_length=50)
    id_card: str = Field(min_length=6, max_length=18)
    dormitory: Optional[str] = Field(default=None, max_length=50)
    address: Optional[str] = Field(default=None, max_length=255)
    phone: Optional[str] = Field(default=None, max_length=20)
    birthday: Optional[str] = None  # YYYY-MM-DD
    gender: Optional[str] = Field(default=None, max_length=10)
    grade_year: int = Field(ge=1900, le=2100)
    major_id: int
    major_dept_id: int
    minor_dept_id: Optional[int] = None
    degree_level: str = Field(min_length=1, max_length=20)
    earned_credits: int = Field(ge=0, default=0)
    password: str = Field(min_length=6, max_length=128)

    @field_validator("gender")
    @classmethod
    def validate_gender(cls, v):
        if v is None:
            return v
        allowed = {"男", "女", "M", "F", "male", "female", "other"}
        if v not in allowed:
            raise ValueError(f"gender must be one of {sorted(allowed)}")
        return v


class StudentUpdate(BaseModel):
    name: Optional[str] = Field(default=None, max_length=50)
    id_card: Optional[str] = Field(default=None, max_length=18)
    dormitory: Optional[str] = Field(default=None, max_length=50)
    address: Optional[str] = Field(default=None, max_length=255)
    phone: Optional[str] = Field(default=None, max_length=20)
    birthday: Optional[str] = None
    gender: Optional[str] = Field(default=None, max_length=10)
    grade_year: Optional[int] = Field(default=None, ge=1900, le=2100)
    major_id: Optional[int] = None
    major_dept_id: Optional[int] = None
    minor_dept_id: Optional[int] = None
    degree_level: Optional[str] = Field(default=None, max_length=20)
    earned_credits: Optional[int] = Field(default=None, ge=0)
    password: Optional[str] = Field(default=None, min_length=6, max_length=128)


class GradeIn(BaseModel):
    student_id: str = Field(min_length=1, max_length=20)
    course_id: str = Field(min_length=1, max_length=20)
    semester: str = Field(min_length=1, max_length=20)
    score: float = Field(ge=0, le=100)

    @field_validator("score")
    @classmethod
    def validate_score(cls, v):
        if v < 0 or v > 100:
            raise ValueError("score must be between 0 and 100")
        return v


class GradeUpdate(BaseModel):
    score: float = Field(ge=0, le=100)

    @field_validator("score")
    @classmethod
    def validate_score(cls, v):
        if v < 0 or v > 100:
            raise ValueError("score must be between 0 and 100")
        return v


class TeacherCourseIn(BaseModel):
    teacher_id: str = Field(min_length=1, max_length=20)
    course_id: str = Field(min_length=1, max_length=20)


# ----------------------------
# Health
# ----------------------------
@app.get("/health")
def health():
    return {"status": "ok"}


# ----------------------------
# Department CRUD
# ----------------------------
@app.post("/departments", dependencies=[Depends(require_roles(Role.admin))])
def create_department(payload: DepartmentIn):
    dept_code = payload.dept_code or generate_code("D", "department", "dept_code")
    sql = """
        INSERT INTO department (dept_code, dept_name, office_location, phone)
        VALUES (%s, %s, %s, %s)
    """
    with get_conn() as conn:
        with conn.cursor() as cur:
            cur.execute(sql, (dept_code, payload.dept_name, payload.office_location, payload.phone))
            dept_id = cur.lastrowid
    return {"message": "department created", "dept_id": dept_id, "dept_code": dept_code}


@app.get("/departments")
def list_departments():
    return fetch_all("SELECT * FROM department ORDER BY dept_id DESC")


@app.get("/departments/{dept_id}")
def get_department(dept_id: int):
    row = fetch_one("SELECT * FROM department WHERE dept_id=%s", (dept_id,))
    if not row:
        raise HTTPException(404, "Department not found")
    return row


@app.put("/departments/{dept_id}", dependencies=[Depends(require_roles(Role.admin))])
def update_department(dept_id: int, payload: DepartmentIn):
    row = fetch_one("SELECT dept_code FROM department WHERE dept_id=%s", (dept_id,))
    if not row:
        raise HTTPException(404, "Department not found")
    dept_code = payload.dept_code or row["dept_code"]
    sql = """
        UPDATE department
        SET dept_code=%s, dept_name=%s, office_location=%s, phone=%s
        WHERE dept_id=%s
    """
    execute(sql, (dept_code, payload.dept_name, payload.office_location, payload.phone, dept_id))
    return {"message": "department updated"}


@app.delete("/departments/{dept_id}", dependencies=[Depends(require_roles(Role.admin))])
def delete_department(dept_id: int):
    row = fetch_one("SELECT 1 FROM department WHERE dept_id=%s", (dept_id,))
    if not row:
        raise HTTPException(404, "Department not found")

    # basic safety checks
    for table, col in [
        ("major", "dept_id"),
        ("course", "dept_id"),
        ("teacher", "dept_id"),
        ("student", "major_dept_id"),
        ("student", "minor_dept_id"),
    ]:
        cnt = fetch_one(f"SELECT COUNT(*) AS c FROM `{table}` WHERE `{col}`=%s", (dept_id,))["c"]
        if cnt > 0:
            raise HTTPException(400, f"Cannot delete department: referenced by {table} records")

    execute("DELETE FROM department WHERE dept_id=%s", (dept_id,))
    return {"message": "department deleted"}


# ----------------------------
# Major CRUD
# ----------------------------
@app.post("/majors", dependencies=[Depends(require_roles(Role.admin))])
def create_major(payload: MajorIn):
    ensure_department_exists(payload.dept_id)
    sql = """
        INSERT INTO major (major_name, dept_id, required_credits_bachelor, required_credits_master)
        VALUES (%s, %s, %s, %s)
    """
    with get_conn() as conn:
        with conn.cursor() as cur:
            cur.execute(sql, (payload.major_name, payload.dept_id, payload.required_credits_bachelor, payload.required_credits_master))
            major_id = cur.lastrowid
    return {"message": "major created", "major_id": major_id}


@app.get("/majors")
def list_majors():
    sql = """
        SELECT m.*, d.dept_name
        FROM major m
        JOIN department d ON m.dept_id=d.dept_id
        ORDER BY m.major_id DESC
    """
    return fetch_all(sql)


@app.get("/majors/{major_id}")
def get_major(major_id: int):
    sql = """
        SELECT m.*, d.dept_name
        FROM major m
        JOIN department d ON m.dept_id=d.dept_id
        WHERE m.major_id=%s
    """
    row = fetch_one(sql, (major_id,))
    if not row:
        raise HTTPException(404, "Major not found")
    return row


@app.put("/majors/{major_id}", dependencies=[Depends(require_roles(Role.admin))])
def update_major(major_id: int, payload: MajorIn):
    if not exists("major", "major_id", major_id):
        raise HTTPException(404, "Major not found")
    ensure_department_exists(payload.dept_id)
    sql = """
        UPDATE major
        SET major_name=%s, dept_id=%s, required_credits_bachelor=%s, required_credits_master=%s
        WHERE major_id=%s
    """
    execute(sql, (payload.major_name, payload.dept_id, payload.required_credits_bachelor, payload.required_credits_master, major_id))
    return {"message": "major updated"}


@app.delete("/majors/{major_id}", dependencies=[Depends(require_roles(Role.admin))])
def delete_major(major_id: int):
    if not exists("major", "major_id", major_id):
        raise HTTPException(404, "Major not found")
    cnt = fetch_one("SELECT COUNT(*) AS c FROM student WHERE major_id=%s", (major_id,))["c"]
    if cnt > 0:
        raise HTTPException(400, "Cannot delete major: referenced by students")
    execute("DELETE FROM major WHERE major_id=%s", (major_id,))
    return {"message": "major deleted"}


# ----------------------------
# Course CRUD
# ----------------------------
@app.post("/courses", dependencies=[Depends(require_roles(Role.admin))])
def create_course(payload: CourseIn):
    ensure_department_exists(payload.dept_id)
    course_id = payload.course_id or generate_code("C", "course", "course_id")
    sql = """
        INSERT INTO course (course_id, course_name, description, hours, credits, degree_level, dept_id)
        VALUES (%s, %s, %s, %s, %s, %s, %s)
    """
    execute(
        sql,
        (
            course_id,
            payload.course_name,
            payload.description,
            payload.hours,
            payload.credits,
            payload.degree_level,
            payload.dept_id,
        ),
    )
    return {"message": "course created", "course_id": course_id}


@app.get("/courses")
def list_courses():
    sql = """
        SELECT c.*, d.dept_name
        FROM course c
        JOIN department d ON c.dept_id=d.dept_id
        ORDER BY c.course_id DESC
    """
    return fetch_all(sql)


@app.get("/courses/list")
def course_list():
    """
    Provided for the UI table:
    course name, hours, credits, and department name.
    """
    sql = """
        SELECT c.course_id, c.course_name, c.hours, c.credits, d.dept_name AS offering_department
        FROM course c
        JOIN department d ON c.dept_id=d.dept_id
        ORDER BY c.course_id DESC
    """
    return fetch_all(sql)


@app.get("/courses/{course_id}")
def get_course(course_id: str):
    sql = """
        SELECT c.*, d.dept_name
        FROM course c
        JOIN department d ON c.dept_id=d.dept_id
        WHERE c.course_id=%s
    """
    row = fetch_one(sql, (course_id,))
    if not row:
        raise HTTPException(404, "Course not found")
    return row


@app.put("/courses/{course_id}", dependencies=[Depends(require_roles(Role.admin))])
def update_course(course_id: str, payload: CourseIn):
    if payload.course_id is not None and payload.course_id != course_id:
        raise HTTPException(400, "course_id cannot be changed via path body mismatch")
    if not exists("course", "course_id", course_id):
        raise HTTPException(404, "Course not found")
    ensure_department_exists(payload.dept_id)
    sql = """
        UPDATE course
        SET course_name=%s, description=%s, hours=%s, credits=%s, degree_level=%s, dept_id=%s
        WHERE course_id=%s
    """
    execute(sql, (payload.course_name, payload.description, payload.hours, payload.credits, payload.degree_level, payload.dept_id, course_id))
    return {"message": "course updated"}


@app.delete("/courses/{course_id}", dependencies=[Depends(require_roles(Role.admin))])
def delete_course(course_id: str):
    if not exists("course", "course_id", course_id):
        raise HTTPException(404, "Course not found")
    # relation safety
    cnt1 = fetch_one("SELECT COUNT(*) AS c FROM grade WHERE course_id=%s", (course_id,))["c"]
    cnt2 = fetch_one("SELECT COUNT(*) AS c FROM teacher_course WHERE course_id=%s", (course_id,))["c"]
    if cnt1 > 0 or cnt2 > 0:
        raise HTTPException(400, "Cannot delete course: referenced by grade or teacher_course")
    execute("DELETE FROM course WHERE course_id=%s", (course_id,))
    return {"message": "course deleted"}


# ----------------------------
# Teacher CRUD
# ----------------------------
@app.post("/teachers", dependencies=[Depends(require_roles(Role.admin))])
def create_teacher(payload: TeacherIn):
    ensure_department_exists(payload.dept_id)
    sql = """
        INSERT INTO teacher (teacher_id, name, dept_id)
        VALUES (%s, %s, %s)
    """
    execute(sql, (payload.teacher_id, payload.name, payload.dept_id))
    return {"message": "teacher created", "teacher_id": payload.teacher_id}


@app.get("/teachers")
def list_teachers():
    sql = """
        SELECT t.*, d.dept_name
        FROM teacher t
        JOIN department d ON t.dept_id=d.dept_id
        ORDER BY t.teacher_id DESC
    """
    return fetch_all(sql)


@app.get("/teachers/{teacher_id}")
def get_teacher(teacher_id: str):
    sql = """
        SELECT t.*, d.dept_name
        FROM teacher t
        JOIN department d ON t.dept_id=d.dept_id
        WHERE t.teacher_id=%s
    """
    row = fetch_one(sql, (teacher_id,))
    if not row:
        raise HTTPException(404, "Teacher not found")
    return row


@app.put("/teachers/{teacher_id}", dependencies=[Depends(require_roles(Role.admin))])
def update_teacher(teacher_id: str, payload: TeacherIn):
    if teacher_id != payload.teacher_id:
        raise HTTPException(400, "teacher_id cannot be changed via path body mismatch")
    if not exists("teacher", "teacher_id", teacher_id):
        raise HTTPException(404, "Teacher not found")
    ensure_department_exists(payload.dept_id)
    sql = """
        UPDATE teacher
        SET name=%s, dept_id=%s
        WHERE teacher_id=%s
    """
    execute(sql, (payload.name, payload.dept_id, teacher_id))
    return {"message": "teacher updated"}


@app.delete("/teachers/{teacher_id}", dependencies=[Depends(require_roles(Role.admin))])
def delete_teacher(teacher_id: str):
    if not exists("teacher", "teacher_id", teacher_id):
        raise HTTPException(404, "Teacher not found")
    cnt = fetch_one("SELECT COUNT(*) AS c FROM teacher_course WHERE teacher_id=%s", (teacher_id,))["c"]
    if cnt > 0:
        raise HTTPException(400, "Cannot delete teacher: referenced by teacher_course")
    execute("DELETE FROM teacher WHERE teacher_id=%s", (teacher_id,))
    return {"message": "teacher deleted"}


# Teacher-course mapping
@app.post("/teacher-courses", dependencies=[Depends(require_roles(Role.admin, Role.teacher))])
def add_teacher_course(payload: TeacherCourseIn, ctx: Dict[str, Optional[str]] = Depends(auth_context)):
    if ctx.get("role") == Role.teacher.value and ctx.get("user_id") != payload.teacher_id:
        raise HTTPException(status_code=403, detail="Teachers can only manage their own course mappings")
    ensure_teacher_exists(payload.teacher_id)
    ensure_course_exists(payload.course_id)
    sql = """
        INSERT INTO teacher_course (teacher_id, course_id)
        VALUES (%s, %s)
    """
    execute(sql, (payload.teacher_id, payload.course_id))
    return {"message": "teacher-course relation created"}


@app.get("/teacher-courses")
def list_teacher_courses(ctx: Dict[str, Optional[str]] = Depends(auth_context)):
    where = ""
    params: Tuple[Any, ...] = ()
    if ctx.get("role") == Role.teacher.value:
        where = "WHERE tc.teacher_id=%s"
        params = (ctx.get("user_id"),)
    sql = """
        SELECT tc.teacher_id, t.name AS teacher_name,
               tc.course_id, c.course_name
        FROM teacher_course tc
        JOIN teacher t ON tc.teacher_id=t.teacher_id
        JOIN course c ON tc.course_id=c.course_id
        {where}
        ORDER BY tc.teacher_id, tc.course_id
    """.format(where=where)
    return fetch_all(sql, params)


@app.delete("/teacher-courses", dependencies=[Depends(require_roles(Role.admin, Role.teacher))])
def delete_teacher_course(
    teacher_id: str = Query(...),
    course_id: str = Query(...),
    ctx: Dict[str, Optional[str]] = Depends(auth_context),
):
    if ctx.get("role") == Role.teacher.value and ctx.get("user_id") != teacher_id:
        raise HTTPException(status_code=403, detail="Teachers can only manage their own course mappings")
    sql = "DELETE FROM teacher_course WHERE teacher_id=%s AND course_id=%s"
    execute(sql, (teacher_id, course_id))
    return {"message": "teacher-course relation deleted"}


# ----------------------------
# Student CRUD
# ----------------------------
@app.post("/students", dependencies=[Depends(require_roles(Role.admin))])
def create_student(payload: StudentIn):
    ensure_major_exists(payload.major_id)
    ensure_department_exists(payload.major_dept_id)
    if payload.minor_dept_id is not None:
        ensure_department_exists(payload.minor_dept_id)

    sql = """
        INSERT INTO student
        (student_id, name, id_card, dormitory, address, phone, birthday, gender, grade_year,
         major_id, major_dept_id, minor_dept_id, degree_level, earned_credits, password)
        VALUES
        (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
    """
    execute(
        sql,
        (
            payload.student_id,
            payload.name,
            payload.id_card,
            payload.dormitory,
            payload.address,
            payload.phone,
            payload.birthday,
            payload.gender,
            payload.grade_year,
            payload.major_id,
            payload.major_dept_id,
            payload.minor_dept_id,
            payload.degree_level,
            payload.earned_credits,
            hash_password(payload.password),
        ),
    )
    return {"message": "student created", "student_id": payload.student_id}


@app.get("/students")
def list_students(ctx: Dict[str, Optional[str]] = Depends(auth_context)):
    where = ""
    params: Tuple[Any, ...] = ()
    role = ctx.get("role")
    if role == Role.student.value:
        where = "WHERE s.student_id=%s"
        params = (ctx.get("user_id"),)
    elif role not in {Role.admin.value, Role.teacher.value}:
        raise HTTPException(status_code=403, detail="Student list requires admin, teacher, or student self role")
    sql = """
        SELECT s.student_id, s.name, s.id_card, s.dormitory, s.address, s.phone, s.birthday, s.gender,
               s.grade_year, s.degree_level, s.earned_credits,
               m.major_name,
               d1.dept_name AS major_dept_name,
               d2.dept_name AS minor_dept_name
        FROM student s
        LEFT JOIN major m ON s.major_id=m.major_id
        LEFT JOIN department d1 ON s.major_dept_id=d1.dept_id
        LEFT JOIN department d2 ON s.minor_dept_id=d2.dept_id
        {where}
        ORDER BY s.student_id DESC
    """.format(where=where)
    return fetch_all(sql, params)


@app.get("/students/{student_id}")
def get_student(student_id: str, ctx: Dict[str, Optional[str]] = Depends(auth_context)):
    role = ctx.get("role")
    if role == Role.student.value and ctx.get("user_id") != student_id:
        raise HTTPException(status_code=403, detail="Students can only view their own profile")
    if role not in {Role.admin.value, Role.teacher.value, Role.student.value}:
        raise HTTPException(status_code=403, detail="Student detail requires a valid role")
    sql = """
        SELECT s.student_id, s.name, s.id_card, s.dormitory, s.address, s.phone, s.birthday, s.gender,
               s.grade_year, s.degree_level, s.earned_credits,
               m.major_name,
               d1.dept_name AS major_dept_name,
               d2.dept_name AS minor_dept_name
        FROM student s
        LEFT JOIN major m ON s.major_id=m.major_id
        LEFT JOIN department d1 ON s.major_dept_id=d1.dept_id
        LEFT JOIN department d2 ON s.minor_dept_id=d2.dept_id
        WHERE s.student_id=%s
    """
    row = fetch_one(sql, (student_id,))
    if not row:
        raise HTTPException(404, "Student not found")
    return row


@app.put("/students/{student_id}", dependencies=[Depends(require_roles(Role.admin))])
def update_student(student_id: str, payload: StudentUpdate):
    if not exists("student", "student_id", student_id):
        raise HTTPException(404, "Student not found")

    updates = []
    params: List[Any] = []

    def push(col: str, value: Any):
        updates.append(f"{col}=%s")
        params.append(value)

    if payload.name is not None:
        push("name", payload.name)
    if payload.id_card is not None:
        push("id_card", payload.id_card)
    if payload.dormitory is not None:
        push("dormitory", payload.dormitory)
    if payload.address is not None:
        push("address", payload.address)
    if payload.phone is not None:
        push("phone", payload.phone)
    if payload.birthday is not None:
        push("birthday", payload.birthday)
    if payload.gender is not None:
        push("gender", payload.gender)
    if payload.grade_year is not None:
        push("grade_year", payload.grade_year)
    if payload.major_id is not None:
        ensure_major_exists(payload.major_id)
        push("major_id", payload.major_id)
    if payload.major_dept_id is not None:
        ensure_department_exists(payload.major_dept_id)
        push("major_dept_id", payload.major_dept_id)
    if payload.minor_dept_id is not None:
        ensure_department_exists(payload.minor_dept_id)
        push("minor_dept_id", payload.minor_dept_id)
    if payload.degree_level is not None:
        push("degree_level", payload.degree_level)
    if payload.earned_credits is not None:
        push("earned_credits", payload.earned_credits)
    if payload.password is not None:
        push("password", hash_password(payload.password))

    if not updates:
        return {"message": "no fields to update"}

    params.append(student_id)
    sql = f"UPDATE student SET {', '.join(updates)} WHERE student_id=%s"
    execute(sql, tuple(params))
    return {"message": "student updated"}


@app.delete("/students/{student_id}", dependencies=[Depends(require_roles(Role.admin))])
def delete_student(student_id: str):
    if not exists("student", "student_id", student_id):
        raise HTTPException(404, "Student not found")
    cnt = fetch_one("SELECT COUNT(*) AS c FROM grade WHERE student_id=%s", (student_id,))["c"]
    if cnt > 0:
        raise HTTPException(400, "Cannot delete student: referenced by grade records")
    execute("DELETE FROM student WHERE student_id=%s", (student_id,))
    return {"message": "student deleted"}


# ----------------------------
# Grade CRUD
# ----------------------------
@app.post("/grades", dependencies=[Depends(require_roles(Role.admin, Role.teacher))])
def create_grade(payload: GradeIn, ctx: Dict[str, Optional[str]] = Depends(auth_context)):
    ensure_student_exists(payload.student_id)
    ensure_course_exists(payload.course_id)
    ensure_teacher_can_manage_course(ctx, payload.course_id)

    sql = """
        INSERT INTO grade (student_id, course_id, semester, score)
        VALUES (%s, %s, %s, %s)
    """
    execute(sql, (payload.student_id, payload.course_id, payload.semester, payload.score))
    recalc_earned_credits(payload.student_id)
    return {"message": "grade created"}


@app.get("/grades")
def list_grades(ctx: Dict[str, Optional[str]] = Depends(auth_context)):
    role = ctx.get("role")
    where = ""
    params: Tuple[Any, ...] = ()
    if role == Role.student.value:
        where = "WHERE g.student_id=%s"
        params = (ctx.get("user_id"),)
    elif role == Role.teacher.value:
        where = "WHERE tc.teacher_id=%s"
        params = (ctx.get("user_id"),)
    elif role != Role.admin.value:
        raise HTTPException(status_code=403, detail="Grade list requires a valid role")
    sql = """
        SELECT DISTINCT g.student_id, s.name AS student_name,
               g.course_id, c.course_name,
               g.semester, g.score
        FROM grade g
        JOIN student s ON g.student_id=s.student_id
        JOIN course c ON g.course_id=c.course_id
        LEFT JOIN teacher_course tc ON tc.course_id=g.course_id
        {where}
        ORDER BY g.semester DESC, g.student_id, g.course_id
    """.format(where=where)
    return fetch_all(sql, params)


@app.get("/grades/student/{student_id}")
def grades_by_student(student_id: str, ctx: Dict[str, Optional[str]] = Depends(auth_context)):
    role = ctx.get("role")
    user_id = ctx.get("user_id")
    if role == "student" and user_id != student_id:
        raise HTTPException(status_code=403, detail="Students can only view their own grades")
    teacher_join = ""
    teacher_where = ""
    params: Tuple[Any, ...] = (student_id,)
    if role == Role.teacher.value:
        teacher_join = "JOIN teacher_course tc ON tc.course_id=g.course_id"
        teacher_where = " AND tc.teacher_id=%s"
        params = (student_id, user_id)
    elif role not in {Role.admin.value, Role.student.value}:
        raise HTTPException(status_code=403, detail="Student grades require a valid role")
    sql = """
        SELECT g.student_id, s.name AS student_name,
               g.course_id, c.course_name,
               g.semester, g.score
        FROM grade g
        JOIN student s ON g.student_id=s.student_id
        JOIN course c ON g.course_id=c.course_id
        {teacher_join}
        WHERE g.student_id=%s{teacher_where}
        ORDER BY g.semester DESC, g.course_id
    """.format(teacher_join=teacher_join, teacher_where=teacher_where)
    return fetch_all(sql, params)


@app.get("/grades/course/{course_id}")
def grades_by_course(course_id: str, ctx: Dict[str, Optional[str]] = Depends(auth_context)):
    ensure_course_exists(course_id)
    ensure_teacher_can_manage_course(ctx, course_id)
    sql = """
        SELECT g.student_id, s.name AS student_name,
               g.course_id, c.course_name,
               g.semester, g.score
        FROM grade g
        JOIN student s ON g.student_id=s.student_id
        JOIN course c ON g.course_id=c.course_id
        WHERE g.course_id=%s
        ORDER BY g.semester DESC, g.student_id
    """
    return fetch_all(sql, (course_id,))


@app.put("/grades/{student_id}/{course_id}/{semester}", dependencies=[Depends(require_roles(Role.admin, Role.teacher))])
def update_grade(
    student_id: str,
    course_id: str,
    semester: str,
    payload: GradeUpdate,
    ctx: Dict[str, Optional[str]] = Depends(auth_context),
):
    ensure_teacher_can_manage_course(ctx, course_id)
    row = fetch_one(
        "SELECT 1 FROM grade WHERE student_id=%s AND course_id=%s AND semester=%s",
        (student_id, course_id, semester),
    )
    if not row:
        raise HTTPException(404, "Grade not found")
    execute(
        "UPDATE grade SET score=%s WHERE student_id=%s AND course_id=%s AND semester=%s",
        (payload.score, student_id, course_id, semester),
    )
    recalc_earned_credits(student_id)
    return {"message": "grade updated"}


@app.delete("/grades/{student_id}/{course_id}/{semester}", dependencies=[Depends(require_roles(Role.admin, Role.teacher))])
def delete_grade(
    student_id: str,
    course_id: str,
    semester: str,
    ctx: Dict[str, Optional[str]] = Depends(auth_context),
):
    ensure_teacher_can_manage_course(ctx, course_id)
    row = fetch_one(
        "SELECT 1 FROM grade WHERE student_id=%s AND course_id=%s AND semester=%s",
        (student_id, course_id, semester),
    )
    if not row:
        raise HTTPException(404, "Grade not found")
    execute(
        "DELETE FROM grade WHERE student_id=%s AND course_id=%s AND semester=%s",
        (student_id, course_id, semester),
    )
    recalc_earned_credits(student_id)
    return {"message": "grade deleted"}


@app.get("/grades/statistics/overall")
def grade_statistics_overall(ctx: Dict[str, Optional[str]] = Depends(auth_context)):
    role = ctx.get("role")
    join = ""
    where = ""
    params: Tuple[Any, ...] = ()
    if role == Role.teacher.value:
        join = "JOIN teacher_course tc ON tc.course_id=g.course_id"
        where = "WHERE tc.teacher_id=%s"
        params = (ctx.get("user_id"),)
    elif role == Role.student.value:
        where = "WHERE g.student_id=%s"
        params = (ctx.get("user_id"),)
    elif role != Role.admin.value:
        raise HTTPException(status_code=403, detail="Grade statistics require a valid role")
    sql = """
        SELECT
            COUNT(*) AS total_records,
            ROUND(AVG(score), 2) AS avg_score,
            MIN(score) AS min_score,
            MAX(score) AS max_score,
            SUM(CASE WHEN score >= 60 THEN 1 ELSE 0 END) AS pass_count,
            SUM(CASE WHEN score < 60 THEN 1 ELSE 0 END) AS fail_count
        FROM grade g
        {join}
        {where}
    """.format(join=join, where=where)
    return fetch_one(sql, params) or {}


@app.get("/grades/statistics/course/{course_id}")
def grade_statistics_by_course(course_id: str, ctx: Dict[str, Optional[str]] = Depends(auth_context)):
    ensure_course_exists(course_id)
    ensure_teacher_can_manage_course(ctx, course_id)
    sql = """
        SELECT
            course_id,
            COUNT(*) AS total_records,
            ROUND(AVG(score), 2) AS avg_score,
            MIN(score) AS min_score,
            MAX(score) AS max_score,
            SUM(CASE WHEN score >= 60 THEN 1 ELSE 0 END) AS pass_count,
            SUM(CASE WHEN score < 60 THEN 1 ELSE 0 END) AS fail_count
        FROM grade
        WHERE course_id=%s
        GROUP BY course_id
    """
    row = fetch_one(sql, (course_id,))
    return row or {"course_id": course_id, "total_records": 0}


# ----------------------------
# Generic query endpoints
# ----------------------------
@app.get("/search/students")
def search_students(keyword: str, ctx: Dict[str, Optional[str]] = Depends(auth_context)):
    if ctx.get("role") not in {Role.admin.value, Role.teacher.value}:
        raise HTTPException(status_code=403, detail="Student search requires admin or teacher role")
    like = f"%{keyword}%"
    sql = """
        SELECT student_id, name, id_card, phone, grade_year, degree_level, earned_credits
        FROM student
        WHERE student_id LIKE %s OR name LIKE %s OR phone LIKE %s OR id_card LIKE %s
        ORDER BY student_id DESC
    """
    return fetch_all(sql, (like, like, like, like))


@app.get("/search/courses")
def search_courses(keyword: str):
    like = f"%{keyword}%"
    sql = """
        SELECT c.course_id, c.course_name, c.hours, c.credits, d.dept_name
        FROM course c
        JOIN department d ON c.dept_id=d.dept_id
        WHERE c.course_id LIKE %s OR c.course_name LIKE %s OR c.description LIKE %s
        ORDER BY c.course_id DESC
    """
    return fetch_all(sql, (like, like, like))


# ----------------------------
# Notes for frontend
# ----------------------------
# Frontend buttons can call these endpoints directly.
# Example:
#   axios.post("/grades", {student_id, course_id, semester, score}, {headers: {"X-Role":"teacher", "X-User-Id":"T001"}})
# and then refresh the table by calling GET /grades or GET /grades/student/{student_id}
