"""Add durable responses, tombstones and file cleanup work."""

import json

import sqlalchemy as sa
from alembic import op
from sqlalchemy.orm import Session

revision = "0002"
down_revision = "0001"


def upgrade():
    connection = op.get_bind()
    # Diagnose inconsistent legacy records before altering anything.
    orphan = connection.execute(
        sa.text("""SELECT e.id FROM experiments e
        LEFT JOIN idempotency_records i ON i.resource_id=e.id AND i.owner_id=e.owner_id
        AND i.key=e.idempotency_key AND i.scope='create_experiment'
        WHERE e.idempotency_key IS NOT NULL AND i.id IS NULL LIMIT 1""")
    ).scalar()
    if orphan:
        raise RuntimeError(
            f"Experiment {orphan} has an idempotency key without a record; request hash cannot be recovered"
        )
    records = (
        connection.execute(sa.text("SELECT * FROM idempotency_records"))
        .mappings()
        .all()
    )
    for record in records:
        if record["scope"] != "create_experiment" or not record["request_hash"]:
            raise RuntimeError(
                f"Cannot reconstruct idempotency record {record['id']}: unsupported scope/hash"
            )
        experiment = connection.execute(
            sa.text("SELECT owner_id FROM experiments WHERE id=:id"),
            {"id": record["resource_id"]},
        ).scalar()
        if experiment is not None and experiment != record["owner_id"]:
            raise RuntimeError(f"Owner mismatch in idempotency record {record['id']}")
    with op.batch_alter_table("idempotency_records") as batch:
        batch.add_column(sa.Column("response_json", sa.Text(), nullable=True))
        batch.add_column(sa.Column("deleted_at", sa.String(32), nullable=True))
    op.create_table(
        "file_cleanup",
        sa.Column("storage_key", sa.String(255), primary_key=True),
        sa.Column("created_at", sa.String(32), nullable=False),
    )
    from app.core.clock import utcnow_iso
    from app.models.experiment import Experiment
    from app.models.samples import IdempotencyRecord
    from app.services.operations import _detail

    with Session(bind=connection) as session:
        for record in session.scalars(sa.select(IdempotencyRecord)):
            experiment = session.get(Experiment, record.resource_id)
            if experiment is None:
                record.deleted_at = utcnow_iso()
                record.request_hash = ""
                record.resource_id = ""
            else:
                result = _detail(session, experiment)
                if result["network_sample"] is None:
                    raise RuntimeError(f"Missing network sample for record {record.id}")
                # Creation precedes evaluation/photo; samples are immutable.
                result.update(
                    status="created",
                    updated_at=experiment.created_at,
                    evaluation=None,
                    photo=None,
                )
                record.response_json = json.dumps(result)
        session.flush()


def downgrade():
    raise RuntimeError("Restore the paired database and photo backup to roll back")
