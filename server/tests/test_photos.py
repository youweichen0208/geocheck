import hashlib

from factories import ONE_PIXEL_JPEG, SYNTHETIC_TOKYO


def create(api, auth):
    result = api.post("/api/v1/experiments", json=SYNTHETIC_TOKYO, headers=auth).json()
    assert (
        api.post(
            f"/api/v1/experiments/{result['id']}/evaluate", headers=auth
        ).status_code
        == 200
    )
    return result


def upload(
    api, auth, experiment_id, content=None, content_type="image/jpeg", headers=None
):
    return api.post(
        f"/api/v1/experiments/{experiment_id}/photo",
        files={"file": ("photo.jpg", content or ONE_PIXEL_JPEG, content_type)},
        headers={**auth, **(headers or {})},
    )


def stored_files(tmp_path):
    return list((tmp_path / "data" / "photos").rglob("*.jpg"))


def test_upload_records_hash_size_and_completes(api, auth):
    experiment = create(api, auth)

    response = upload(api, auth, experiment["id"])

    assert response.status_code == 201
    photo = response.json()
    assert photo["sha256"] == hashlib.sha256(ONE_PIXEL_JPEG).hexdigest()
    assert photo["size_bytes"] == len(ONE_PIXEL_JPEG)

    detail = api.get(f"/api/v1/experiments/{experiment['id']}", headers=auth).json()
    assert detail["status"] == "completed"
    assert detail["photo"]["sha256"] == photo["sha256"]
    assert "url" not in detail["photo"]


def test_upload_writes_exactly_one_file(api, auth, tmp_path):
    experiment = create(api, auth)

    upload(api, auth, experiment["id"])

    files = stored_files(tmp_path)
    assert len(files) == 1
    assert files[0].read_bytes() == ONE_PIXEL_JPEG


def test_duplicate_upload_is_rejected(api, auth, tmp_path):
    experiment = create(api, auth)
    upload(api, auth, experiment["id"])

    response = upload(api, auth, experiment["id"])

    assert response.status_code == 409
    assert response.json()["error"]["code"] == "photo_exists"
    assert len(stored_files(tmp_path)) == 1


def test_upload_over_the_limit_is_rejected(api, auth, tmp_path):
    experiment = create(api, auth)

    response = upload(
        api, auth, experiment["id"], content=b"\xff\xd8\xff" + b"0" * (11 * 1024 * 1024)
    )

    assert response.status_code == 413
    assert stored_files(tmp_path) == []


def test_non_jpeg_content_type_is_rejected(api, auth):
    experiment = create(api, auth)

    response = upload(api, auth, experiment["id"], content_type="image/png")

    assert response.status_code == 415


def test_bytes_without_jpeg_marker_are_rejected(api, auth, tmp_path):
    experiment = create(api, auth)

    response = upload(api, auth, experiment["id"], content=b"definitely not a jpeg")

    assert response.status_code == 415
    assert stored_files(tmp_path) == []


def test_upload_to_unknown_experiment_is_404(api, auth):
    assert upload(api, auth, "nope").status_code == 404


def test_delete_removes_the_stored_file(api, auth, tmp_path):
    experiment = create(api, auth)
    upload(api, auth, experiment["id"])

    assert (
        api.delete(f"/api/v1/experiments/{experiment['id']}", headers=auth).status_code
        == 204
    )
    assert stored_files(tmp_path) == []


def test_upload_requires_auth(api, auth):
    experiment = create(api, auth)

    response = api.post(
        f"/api/v1/experiments/{experiment['id']}/photo",
        files={"file": ("photo.jpg", ONE_PIXEL_JPEG, "image/jpeg")},
    )

    assert response.status_code == 401


def test_upload_requires_evaluation(api, auth):
    experiment = api.post(
        "/api/v1/experiments", json=SYNTHETIC_TOKYO, headers=auth
    ).json()
    response = upload(api, auth, experiment["id"])
    assert response.status_code == 409
    assert response.json()["error"]["code"] == "invalid_state"


def test_reevaluation_keeps_completed(api, auth):
    experiment = create(api, auth)
    assert upload(api, auth, experiment["id"]).status_code == 201
    path = f"/api/v1/experiments/{experiment['id']}"
    assert api.post(path + "/evaluate", headers=auth).status_code == 200
    assert api.get(path, headers=auth).json()["status"] == "completed"


def test_corrupt_jpeg_is_rejected(api, auth):
    experiment = create(api, auth)
    assert (
        upload(api, auth, experiment["id"], content=b"\xff\xd8\xffgarbage").status_code
        == 415
    )
