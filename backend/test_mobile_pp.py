from uuid import uuid4

from fastapi.testclient import TestClient

from app.mobile_pp import create, PREFIX
from app.core.store import store
from app.features.flights.holds import namespace


def test_mobile_scope():
    token = "x"*40
    with TestClient(create(token)) as client:
        for path in ("/health", PREFIX+"/holds", PREFIX+"/search"):
            assert client.get(path).status_code == 401
        client.headers["Authorization"] = "Bearer "+token
        assert client.get("/health").json()["environment"]=="travelport_pp"
        for path in ("/docs","/v1/bookings",PREFIX+"/check",PREFIX+"/holds/"+str(uuid4())+"/card"):
            assert client.post(path,json={}).status_code==404
        assert client.post(PREFIX+"/holds",json={"quote_id":str(uuid4())}).status_code==404
        assert client.post(PREFIX+"/search",json={"q":"x"*9000}).status_code==413
        store().change(namespace("mpepo-private-pp"),"q",lambda _:{"id":"q","session":"hidden","attempt":"hidden"})
        assert client.get(PREFIX+"/holds").json()==[{"id":"q"}]
