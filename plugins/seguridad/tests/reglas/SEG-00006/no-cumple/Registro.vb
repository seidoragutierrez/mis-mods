Imports System.IO
Imports System.Web

Public Module Registro
    Public Sub Escribir(ByVal texto As String)
        File.AppendAllText(HttpContext.Current.Server.MapPath("~/Log.txt"), texto)
    End Sub
End Module