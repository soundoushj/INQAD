import uuid

from tests.conftest import API


def op(entity, action, **kw):
    return {"op_id": uuid.uuid4().hex, "entity": entity, "action": action, **kw}


def push(client, h, ops):
    r = client.post(f"{API}/sync/push", json={"device_id": "dev1", "operations": ops}, headers=h)
    assert r.status_code == 200, r.text
    return r.json()


def test_queue_replay_is_idempotent_and_ordered(client, user_a):
    fid = str(uuid.uuid4())
    ops = [op("profile", "update", data={"full_name": "Samira K.", "family_count": 4}),
           op("family_member", "create", entity_id=fid, data={"full_name": "Yacine Khelifi", "relationship": "son"}),
           op("medical", "update", entity_id=fid, data={"allergies": ["peanuts"]}),
           op("contact", "create", data={"name": "Dr Farid", "phone": "0555000111"})]
    first = push(client, user_a, ops)
    assert [r["status"] for r in first["results"]] == ["applied"] * 4
    again = push(client, user_a, ops)  # network retry of the same queue
    assert all(r["replayed"] for r in again["results"])
    assert len(client.get(f"{API}/family", headers=user_a).json()) == 1
    assert len(client.get(f"{API}/contacts", headers=user_a).json()) == 1
    assert client.get(f"{API}/profile", headers=user_a).json()["version"] == 2  # applied once


def test_conflict_force_and_rejection(client, user_a):
    fid = str(uuid.uuid4())
    push(client, user_a, [op("family_member", "create", entity_id=fid, data={"full_name": "Meriem K", "relationship": "daughter"})])
    client.patch(f"{API}/family/{fid}", json={"notes": "server edit"}, headers=user_a)  # version 2 on the server
    res = push(client, user_a, [op("family_member", "update", entity_id=fid, base_version=1, data={"notes": "offline edit"})])["results"][0]
    assert res["status"] == "conflict" and res["data"]["notes"] == "server edit"
    forced = push(client, user_a, [op("family_member", "update", entity_id=fid, base_version=1, force=True, data={"notes": "offline edit"})])["results"][0]
    assert forced["status"] == "applied" and forced["data"]["notes"] == "offline edit"
    bad = push(client, user_a, [op("family_member", "create", data={"full_name": "X", "relationship": "son"})])["results"][0]
    assert bad["status"] == "rejected" and bad["error"]["code"] == "validation_error"


def test_duplicate_prevention_offline_double_create(client, user_a):
    a = op("contact", "create", data={"name": "Dr Farid", "phone": "0555000111"})
    b = op("contact", "create", data={"name": "Dr Farid", "phone": "0555000111"})  # different op_id and id, same person
    r = push(client, user_a, [a, b])["results"]
    assert [x["status"] for x in r] == ["applied", "duplicate"] and r[0]["entity_id"] == r[1]["entity_id"]


def test_delete_tombstone_and_pull(client, user_a):
    cid = str(uuid.uuid4())
    push(client, user_a, [op("contact", "create", entity_id=cid, data={"name": "Dr Farid", "phone": "0555000111"})])
    cursor = client.get(f"{API}/sync/pull", headers=user_a).json()["cursor"]
    push(client, user_a, [op("contact", "delete", entity_id=cid)])
    changes = client.get(f"{API}/sync/pull", params={"cursor": cursor}, headers=user_a).json()["changes"]
    assert changes["contacts"] and changes["contacts"][0]["deleted"] is True
    assert push(client, user_a, [op("contact", "delete", entity_id=cid)])["results"][0]["status"] == "duplicate"


def test_sync_cannot_touch_other_users_data(client, user_a, user_b):
    fid = str(uuid.uuid4())
    push(client, user_a, [op("family_member", "create", entity_id=fid, data={"full_name": "Meriem K", "relationship": "daughter"})])
    r = push(client, user_b, [op("family_member", "update", entity_id=fid, data={"notes": "hack"}), op("family_member", "create", entity_id=fid, data={"full_name": "Zed Zed", "relationship": "son"})])["results"]
    assert r[0]["status"] == "rejected" and r[1]["status"] == "rejected"
    assert client.get(f"{API}/family", headers=user_a).json()[0]["notes"] is None


def test_batch_limits(client, user_a):
    ops = [op("emergency_call", "create", data={"service": "Police"}) for _ in range(101)]
    assert client.post(f"{API}/sync/push", json={"operations": ops}, headers=user_a).status_code == 422
