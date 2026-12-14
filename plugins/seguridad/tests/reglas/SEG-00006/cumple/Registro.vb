Imports System.IO
Imports System.Configuration

Public Module Registro
    Public Sub Escribir(ByVal texto As String)
        File.AppendAllText(Path.Combine(ConfigurationManager.AppSettings("RutaLog"), "log.txt"), texto)
    End Sub
End Module