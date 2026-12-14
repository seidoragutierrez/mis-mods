Imports System.IO
Imports System.Web
Imports System.Web.SessionState

Public Class Subir
    Implements IHttpHandler, IRequiresSessionState

    Private Shared ReadOnly Permitidas As String() = {".pdf", ".png", ".jpg", ".xlsx"}

    Sub ProcessRequest(ByVal context As HttpContext) Implements IHttpHandler.ProcessRequest
        If context.Session("Usuario") Is Nothing Then
            context.Response.StatusCode = 401
            Return
        End If
        Dim carpeta As String = Configuration.ConfigurationManager.AppSettings("RutaSubidas")
        For i As Integer = 0 To context.Request.Files.Count - 1
            Dim fichero As HttpPostedFile = context.Request.Files(i)
            Dim extension As String = Path.GetExtension(Path.GetFileName(fichero.FileName)).ToLowerInvariant()
            If Array.IndexOf(Permitidas, extension) < 0 OrElse fichero.ContentLength > 10485760 Then
                context.Response.StatusCode = 415
                Return
            End If
            fichero.SaveAs(Path.Combine(carpeta, Guid.NewGuid().ToString("N") & extension))
        Next
    End Sub

    ReadOnly Property IsReusable() As Boolean Implements IHttpHandler.IsReusable
        Get
            Return False
        End Get
    End Property
End Class