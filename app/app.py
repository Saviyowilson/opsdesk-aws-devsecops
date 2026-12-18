from uuid import uuid4

from db import get_db_connection
from flask import Flask, abort, redirect, render_template, request

app = Flask(__name__)

@app.route("/")
def home():
    connection = get_db_connection()

    try:
        with connection.cursor() as cursor:
            cursor.execute(
                "SELECT * FROM incidents ORDER BY created_at DESC"
            )
            incidents = cursor.fetchall()
    finally:
        connection.close()

    return render_template("index.html", incidents=incidents)


@app.route("/add", methods=["POST"])
def add_incident():
    title = request.form["title"].strip()
    description = request.form["description"].strip()
    priority = request.form["priority"]

    if not title or len(title) > 255 or not description:
        abort(400)

    if priority not in ["Low", "Medium", "High", "Critical"]:
        abort(400)

    connection = get_db_connection()

    try:
        with connection.cursor() as cursor:
            cursor.execute(
                """INSERT INTO incidents
                (id, title, description, priority, status)
                VALUES (%s, %s, %s, %s, %s)""",
                (str(uuid4()), title, description, priority, "Open")
            )

        connection.commit()
    finally:
        connection.close()

    return redirect("/")


@app.route("/update/<incident_id>", methods=["POST"])
def update_incident(incident_id):
    status = request.form["status"]

    if status not in ["Open", "In Progress", "Resolved"]:
        abort(400)

    connection = get_db_connection()

    try:
        with connection.cursor() as cursor:
            cursor.execute(
                "UPDATE incidents SET status=%s WHERE id=%s",
                (status, incident_id)
            )

        connection.commit()
    finally:
        connection.close()

    return redirect("/")


@app.route("/delete/<incident_id>", methods=["POST"])
def delete_incident(incident_id):
    connection = get_db_connection()

    try:
        with connection.cursor() as cursor:
            cursor.execute(
                "DELETE FROM incidents WHERE id=%s",
                (incident_id,)
            )

        connection.commit()
    finally:
        connection.close()

    return redirect("/")


@app.route("/health")
def health():
    return {"status": "healthy"}, 200


if __name__ == "__main__":
    app.run(host="127.0.0.1", port=5000)
