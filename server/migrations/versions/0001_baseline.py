"""Frozen original schema; also adopts a validated legacy database."""

from alembic import op
from sqlalchemy import inspect

revision = "0001"
down_revision = None
statements = [
    "\nCREATE TABLE experiments (\n\tid VARCHAR(26) NOT NULL, \n\towner_id VARCHAR(64) NOT NULL, \n\tmode VARCHAR(16) NOT NULL, \n\tstatus VARCHAR(16) NOT NULL, \n\tfixture_id VARCHAR(64), \n\tidempotency_key VARCHAR(128), \n\tcreated_at VARCHAR(20) NOT NULL, \n\tupdated_at VARCHAR(20) NOT NULL, \n\tPRIMARY KEY (id), \n\tCONSTRAINT ck_experiments_mode CHECK (mode IN ('observed', 'synthetic')), \n\tCONSTRAINT ck_experiments_status CHECK (status IN ('created', 'evaluated', 'completed')), \n\tCONSTRAINT ck_experiments_fixture_pairing CHECK ((mode = 'synthetic' AND fixture_id IS NOT NULL) OR (mode = 'observed' AND fixture_id IS NULL)), \n\tCONSTRAINT uq_experiments_idempotency UNIQUE (owner_id, idempotency_key)\n)\n",
    "CREATE INDEX ix_experiments_owner_id ON experiments (owner_id)",
    '\nCREATE TABLE idempotency_records (\n\tid VARCHAR(26) NOT NULL, \n\towner_id VARCHAR(64) NOT NULL, \n\t"key" VARCHAR(128) NOT NULL, \n\tscope VARCHAR(32) NOT NULL, \n\tresource_id VARCHAR(26) NOT NULL, \n\tstatus_code INTEGER NOT NULL, \n\trequest_hash VARCHAR(64) NOT NULL, \n\tcreated_at VARCHAR(20) NOT NULL, \n\tPRIMARY KEY (id), \n\tCONSTRAINT uq_idempotency_scope UNIQUE (owner_id, "key", scope)\n)\n',
    "\nCREATE TABLE evaluations (\n\tid VARCHAR(26) NOT NULL, \n\texperiment_id VARCHAR(26) NOT NULL, \n\tresult VARCHAR(16) NOT NULL, \n\tdistance_km FLOAT, \n\trule_version VARCHAR(32) NOT NULL, \n\treasons TEXT NOT NULL, \n\tevaluated_at VARCHAR(20) NOT NULL, \n\tPRIMARY KEY (id), \n\tCONSTRAINT ck_evaluation_result CHECK (result IN ('compatible', 'different', 'unknown')), \n\tCONSTRAINT ck_evaluation_distance_required CHECK (result = 'unknown' OR distance_km IS NOT NULL), \n\tFOREIGN KEY(experiment_id) REFERENCES experiments (id) ON DELETE CASCADE\n)\n",
    "CREATE INDEX ix_evaluations_experiment_id ON evaluations (experiment_id)",
    "\nCREATE TABLE location_samples (\n\tid VARCHAR(26) NOT NULL, \n\texperiment_id VARCHAR(26) NOT NULL, \n\tlat FLOAT NOT NULL, \n\tlon FLOAT NOT NULL, \n\taccuracy_m FLOAT NOT NULL, \n\tsource VARCHAR(16) NOT NULL, \n\tpermission_state VARCHAR(16) NOT NULL, \n\tcaptured_at VARCHAR(20) NOT NULL, \n\tPRIMARY KEY (id), \n\tCONSTRAINT ck_location_lat CHECK (lat BETWEEN -90 AND 90), \n\tCONSTRAINT ck_location_lon CHECK (lon BETWEEN -180 AND 180), \n\tCONSTRAINT ck_location_accuracy CHECK (accuracy_m >= 0), \n\tCONSTRAINT ck_location_source CHECK (source IN ('device', 'synthetic')), \n\tCONSTRAINT ck_location_permission CHECK (permission_state IN ('granted', 'denied', 'unavailable')), \n\tUNIQUE (experiment_id), \n\tFOREIGN KEY(experiment_id) REFERENCES experiments (id) ON DELETE CASCADE\n)\n",
    "\nCREATE TABLE network_samples (\n\tid VARCHAR(26) NOT NULL, \n\texperiment_id VARCHAR(26) NOT NULL, \n\tsource VARCHAR(20) NOT NULL, \n\tmasked_ip VARCHAR(64) NOT NULL, \n\tip_hash VARCHAR(64) NOT NULL, \n\tfixture_id VARCHAR(64), \n\tcountry VARCHAR(8), \n\tcity VARCHAR(128), \n\tlat FLOAT, \n\tlon FLOAT, \n\tradius_km FLOAT, \n\tdb_version VARCHAR(64), \n\tcaptured_at VARCHAR(20) NOT NULL, \n\tPRIMARY KEY (id), \n\tCONSTRAINT ck_network_source CHECK (source IN ('server_observed', 'fixture')), \n\tCONSTRAINT ck_network_fixture_pairing CHECK ((source = 'fixture' AND fixture_id IS NOT NULL) OR (source = 'server_observed' AND fixture_id IS NULL)), \n\tCONSTRAINT ck_network_lat CHECK (lat IS NULL OR lat BETWEEN -90 AND 90), \n\tCONSTRAINT ck_network_lon CHECK (lon IS NULL OR lon BETWEEN -180 AND 180), \n\tCONSTRAINT ck_network_radius CHECK (radius_km IS NULL OR radius_km >= 0), \n\tUNIQUE (experiment_id), \n\tFOREIGN KEY(experiment_id) REFERENCES experiments (id) ON DELETE CASCADE\n)\n",
    "\nCREATE TABLE photos (\n\tid VARCHAR(26) NOT NULL, \n\texperiment_id VARCHAR(26) NOT NULL, \n\tstorage_key VARCHAR(255) NOT NULL, \n\tsha256 VARCHAR(64) NOT NULL, \n\tsize_bytes INTEGER NOT NULL, \n\tcreated_at VARCHAR(20) NOT NULL, \n\tPRIMARY KEY (id), \n\tCONSTRAINT ck_photo_size CHECK (size_bytes > 0), \n\tCONSTRAINT ck_photo_sha256 CHECK (length(sha256) = 64), \n\tUNIQUE (experiment_id), \n\tFOREIGN KEY(experiment_id) REFERENCES experiments (id) ON DELETE CASCADE\n)\n",
]


def upgrade():
    existing = set(inspect(op.get_bind()).get_table_names()) - {"alembic_version"}
    expected = {
        "experiments",
        "location_samples",
        "network_samples",
        "evaluations",
        "photos",
        "idempotency_records",
    }
    if existing:
        if existing != expected:
            raise RuntimeError("Unrecognized legacy tables: " + repr(existing))
        return
    for sql in statements:
        op.execute(sql)


def downgrade():
    raise RuntimeError("Restore the paired database and photo backup to roll back")
