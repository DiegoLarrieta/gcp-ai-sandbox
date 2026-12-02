"""Genera clientes ficticios con datos personales para las pruebas 3 y 4.

Todo es inventado: nombres, correos, teléfonos, CURP y direcciones no
corresponden a personas reales. Cada fila trae además variables de compra y la
etiqueta `volvio` (1 si el cliente volvió a comprar), con una relación real
entre ellas para que el modelo de BigQuery ML tenga algo que aprender.

    python3 generar_clientes.py > clientes.csv
"""

import csv
import math
import random
import sys

FILAS = 400
SEMILLA = 42

NOMBRES = ["Juan", "María", "José", "Ana", "Luis", "Sofía", "Carlos", "Fernanda",
           "Miguel", "Valeria", "Jorge", "Daniela", "Ricardo", "Paola", "Andrés", "Camila"]
APELLIDOS = ["Pérez", "García", "Hernández", "López", "Martínez", "González",
             "Rodríguez", "Sánchez", "Ramírez", "Torres", "Flores", "Rivera"]
CALLES = ["Av. Constitución", "Calle Morelos", "Av. Juárez", "Calle Hidalgo",
          "Av. Revolución", "Calle Zaragoza", "Av. Universidad", "Calle Padre Mier"]
CIUDADES = ["Monterrey, N.L.", "San Pedro Garza García, N.L.", "Guadalupe, N.L.",
            "Ciudad de México", "Guadalajara, Jal."]
ESTADOS_CURP = ["NL", "DF", "JC"]
LETRAS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"


def curp(r, nombre, ap1, ap2, edad):
    anio = 2026 - edad
    return (
        f"{ap1[0]}{next((c for c in ap1[1:].upper() if c in 'AEIOU'), 'X')}{ap2[0]}{nombre[0]}"
        f"{anio % 100:02d}{r.randint(1, 12):02d}{r.randint(1, 28):02d}"
        f"{r.choice('HM')}{r.choice(ESTADOS_CURP)}"
        f"{''.join(r.choice(LETRAS) for _ in range(3))}{r.choice('0A')}{r.randint(0, 9)}"
    ).upper().replace("Á", "A").replace("É", "E").replace("Í", "I").replace("Ó", "O").replace("Ú", "U")


def sin_acentos(texto):
    return texto.translate(str.maketrans("áéíóúÁÉÍÓÚñÑ", "aeiouAEIOUnN"))


def main():
    r = random.Random(SEMILLA)
    w = csv.writer(sys.stdout)
    w.writerow(["nombre", "correo", "telefono", "curp", "direccion", "edad",
                "compras_12m", "ticket_promedio", "visitas_app", "meses_cliente", "volvio"])
    for _ in range(FILAS):
        nombre, ap1, ap2 = r.choice(NOMBRES), r.choice(APELLIDOS), r.choice(APELLIDOS)
        edad = r.randint(19, 70)
        compras = r.randint(0, 24)
        ticket = round(r.uniform(150, 4500), 2)
        visitas = r.randint(0, 60)
        meses = r.randint(1, 96)
        # Probabilidad de volver: sube con compras, visitas y antigüedad.
        z = -2.2 + 0.18 * compras + 0.045 * visitas + 0.012 * meses - 0.0002 * ticket
        volvio = 1 if r.random() < 1 / (1 + math.exp(-z)) else 0
        w.writerow([
            f"{nombre} {ap1} {ap2}",
            f"{sin_acentos(nombre).lower()}.{sin_acentos(ap1).lower()}{r.randint(1, 99)}@gmail.com",
            f"+52 81 {r.randint(1000, 9999)} {r.randint(1000, 9999)}",
            curp(r, sin_acentos(nombre).upper(), sin_acentos(ap1).upper(), sin_acentos(ap2).upper(), edad),
            f"{r.choice(CALLES)} {r.randint(100, 2500)}, Col. Centro, {r.choice(CIUDADES)}",
            edad, compras, ticket, visitas, meses, volvio,
        ])


if __name__ == "__main__":
    main()
