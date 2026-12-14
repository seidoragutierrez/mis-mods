Public Module Conexion
    Public Function Cadena() As String
        Return Environment.GetEnvironmentVariable("DEMO_BD")
    End Function

    Public Function Etiqueta() As String
        Dim sMensajePassword As String = "Contraseña"
        Return sMensajePassword
    End Function
End Module