from fastapi import FastAPI
from app.features.flights.routes import router as flights
from app.features.bookings.routes import router as bookings

app = FastAPI(title="Mpepo • Simulation", version="0.1.0")
app.include_router(flights, prefix="/v1")
app.include_router(bookings, prefix="/v1")
