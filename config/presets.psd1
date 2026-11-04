@{
    Entrada = @{
        Orden       = 1
        Etiqueta    = 'Entrada (Antes)'
        Descripcion = 'Auditoria inicial de recepcion: Hardware/SMART, Red/Hosts, Arranque, AV, Defender, Estado y Benchmark (60s)'
        Pasos       = @('Hardware', 'NetworkAudit', 'Persistence', 'Antivirus', 'SystemState', 'Defender', 'Benchmark')
    }
    Salida = @{
        Orden       = 2
        Etiqueta    = 'Salida (Despues)'
        Descripcion = 'Auditoria final post-mantenimiento: Hardware/SMART, Red/Hosts, Arranque, AV, Estado y Benchmark (60s) para comparar vs Entrada'
        Pasos       = @('Hardware', 'NetworkAudit', 'Persistence', 'Antivirus', 'SystemState', 'Benchmark')
    }
    Rapido = @{
        Orden       = 3
        Etiqueta    = 'Diagnostico Rapido'
        Descripcion = 'Chequeo express (~10s): Hardware/SMART, Red/Hosts, Arranque, Antivirus y Estado (sin Defender ni espera de Benchmark)'
        Pasos       = @('Hardware', 'NetworkAudit', 'Persistence', 'Antivirus', 'SystemState')
    }
    BenchmarkSolo = @{
        Orden       = 4
        Etiqueta    = 'Benchmark Reposo'
        Descripcion = 'Solo medicion de rendimiento pasivo en reposo (CPU, RAM, Temperatura y Procesos de fondo)'
        Pasos       = @('Benchmark')
    }
    Completo = @{
        Orden       = 5
        Etiqueta    = 'Auditoria Completa'
        Descripcion = 'Sondeo exhaustivo sin espera de Benchmark: Hardware/SMART, Red/Hosts, Arranque, AV, Inventario y Scan Defender'
        Pasos       = @('Hardware', 'NetworkAudit', 'Persistence', 'Antivirus', 'SystemState', 'Defender')
    }
    SoloLectura = @{
        Orden       = 6
        Etiqueta    = 'Solo Lectura'
        Descripcion = 'Alias de Diagnostico Rapido (sin escaneo activo de Defender ni Benchmark)'
        Pasos       = @('Hardware', 'NetworkAudit', 'Persistence', 'Antivirus', 'SystemState')
    }
    ConBenchmark = @{
        Orden       = 7
        Etiqueta    = 'Sondeo + Benchmark'
        Descripcion = 'Alias de Salida: Diagnostico general + medicion en reposo'
        Pasos       = @('Hardware', 'NetworkAudit', 'Persistence', 'Antivirus', 'SystemState', 'Benchmark')
    }
}
